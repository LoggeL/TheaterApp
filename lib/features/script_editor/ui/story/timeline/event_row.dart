import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../kit/kit.dart';
import 'timeline_model.dart';

/// What a row asks of its page. Everything goes by the id of the event, so
/// that a row may stay as it is while others change.
abstract interface class TimelineHost {
  StoryDesk get desk;

  /// The event that is being dragged, and where it would go.
  ValueListenable<Dragged?> get dragging;

  EventNodes nodesOf(String id);

  /// The row gets its tools, and the one before gives them up.
  void open(String id);

  /// Enter in the title.
  void next(String id);

  /// Backspace in an empty title; false when something is written.
  bool removeBlank(String id);
  void add({String? before, String? after});
  void step(String id, int by);
  void moveTo(String id);
  void delete(String id);
  void describe(String id);
  void writeTime(String id, String text);

  /// Gives one event of a group a time of its own, or that of the one before.
  void ownTime(String id);
  void sameTime(String id);
  void pickFigures(String id);
  void pickScene(String id);

  /// What the menu has to know; asked when it opens.
  ({bool first, bool last, bool follows, bool later}) placeOf(String id);

  void dragStart(String id);
  void dragMove(Offset position);
  void dragEnd();
}

/// [id] is on its way and would now go before or behind [to].
typedef Dragged = ({String id, String? to, bool before});

/// The fields of an event.
class EventNodes {
  EventNodes(String id)
    : title = FocusNode(debugLabel: 'event title $id'),
      time = FocusNode(debugLabel: 'event time $id'),
      text = FocusNode(debugLabel: 'event text $id');
  final FocusNode title, time, text;

  void dispose() {
    title.dispose();
    time.dispose();
    text.dispose();
  }
}

/// How much room a row has.
enum RowRoom {
  /// The time stands before the line, everything else behind it.
  wide,

  /// The time stands above the title.
  narrow,

  /// Large text: the buttons go below, too.
  stacked;

  /// The width of the time before the line.
  double get time => this == wide ? 176 : 0;

  /// The dot is as large as a finger; the line runs through its middle.
  static const dot = 44.0;
  double get line => time + dot / 2;
}

/// How a row stands on the page right now.
typedef RowLooks = ({
  RowRoom room,
  bool first,
  bool open,
  bool describing,
  bool timing,
  bool lit,
});

/// One event to write on. Its dot takes it along the line.
class EventRow extends StatefulWidget {
  const EventRow({
    super.key,
    required this.row,
    required this.looks,
    required this.host,
  });
  final TimelineRow row;
  final RowLooks looks;
  final TimelineHost host;

  @override
  State<EventRow> createState() => _EventRowState();
}

class _EventRowState extends State<EventRow>
    with AutomaticKeepAliveClientMixin {
  /// A row that is dragged away must not go: it hears where that ends.
  bool _away = false;

  StoryCard get _event => widget.row.event;
  String get _id => _event.id;
  TimelineHost get _host => widget.host;
  RowLooks get _looks => widget.looks;

  @override
  bool get wantKeepAlive => _away;

  KeyEventResult _key(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final keys = HardwareKeyboard.instance, key = event.logicalKey;
    final command = keys.isControlPressed || keys.isMetaPressed;
    if (command &&
        (key == LogicalKeyboardKey.enter ||
            key == LogicalKeyboardKey.numpadEnter)) {
      if (event is KeyDownEvent) _host.add(after: _id);
      return KeyEventResult.handled;
    }
    if (keys.isAltPressed && !command) {
      if (key == LogicalKeyboardKey.arrowUp) {
        _host.step(_id, -1);
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.arrowDown) {
        _host.step(_id, 1);
        return KeyEventResult.handled;
      }
    }
    if (key == LogicalKeyboardKey.backspace &&
        event is KeyDownEvent &&
        _host.nodesOf(_id).title.hasFocus &&
        _host.removeBlank(_id)) {
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _drag(bool away) {
    _away = away;
    updateKeepAlive();
    away ? _host.dragStart(_id) : _host.dragEnd();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return ValueListenableBuilder(
      valueListenable: _host.dragging,
      builder: (context, dragged, child) => CustomPaint(
        foregroundPainter: dragged?.to != _id
            ? null
            : _DropMark(
                before: dragged!.before,
                from: _looks.room.time,
                color: Theme.of(context).colorScheme.primary,
              ),
        child: Opacity(opacity: dragged?.id == _id ? .35 : 1, child: child),
      ),
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onKeyEvent: _key,
        onFocusChange: (inside) {
          if (inside) _host.open(_id);
        },
        child: FocusTraversalGroup(child: _content(context)),
      ),
    );
  }

  Widget _content(BuildContext context) {
    final row = widget.row, room = _looks.room;
    final theme = Theme.of(context), scheme = theme.colorScheme;
    final time = _time(context);
    // Fields are less high with a mouse; the first line keeps to the dot.
    final inset = 4 - theme.visualDensity.baseSizeAdjustment.dy / 2;
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: 'Ereignis: ${StoryBook.cardLabel(_event)}',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (row.curtain) _Curtain(room: room),
          CustomPaint(
            painter: LinePainter(
              x: room.line,
              from: _looks.first ? _top + RowRoom.dot / 2 : 0,
              dot: _top + RowRoom.dot / 2,
              color: scheme.outlineVariant,
            ),
            child: Padding(
              padding: EdgeInsets.only(top: _top),
              child: _Lit(
                lit: _looks.lit,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (room == RowRoom.wide)
                      SizedBox(
                        width: room.time,
                        child: Padding(
                          padding: EdgeInsets.only(
                            left: InlineField.inset,
                            top: inset,
                            right: StageSpace.xs,
                          ),
                          child: time,
                        ),
                      ),
                    _Dot(
                      key: ValueKey('event-dot-$_id'),
                      event: _event,
                      onStage: row.scene?.scene?.parked == false,
                      onStart: () => _drag(true),
                      onMove: _host.dragMove,
                      onEnd: () => _drag(false),
                    ),
                    Expanded(
                      child: GestureDetector(
                        behavior: HitTestBehavior.translucent,
                        excludeFromSemantics: true,
                        onTap: () => _host.open(_id),
                        child: Padding(
                          padding: EdgeInsets.fromLTRB(
                            StageSpace.s,
                            inset,
                            StageSpace.s,
                            StageSpace.s,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (room != RowRoom.wide) ?time,
                              ..._words(context),
                              _below(context),
                            ],
                          ),
                        ),
                      ),
                    ),
                    if (room != RowRoom.stacked) _menu(),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Above the dot: what has the same time stands closer together.
  double get _top => widget.row.curtain || _looks.first
      ? 0
      : widget.row.opens
      ? StageSpace.l
      : 0;

  /// The time, where it is not the one above. Without one it only takes up
  /// room while the row is open, or when the one above does not hold here.
  Widget? _time(BuildContext context) {
    final row = widget.row, wide = _looks.room == RowRoom.wide;
    final asks = _looks.open || row.asks;
    if (!row.opens) return null;
    if (!wide && !asks && !_looks.timing && _event['when'].isEmpty) return null;
    final scheme = Theme.of(context).colorScheme;
    final count = row.together.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StoryField(
          'when',
          key: ValueKey('event-when-$_id'),
          kind: CardKind.event,
          value: _event['when'],
          caption: false,
          hint: asks ? 'Wann?' : null,
          about: StoryBook.cardLabel(_event),
          style: (wide ? StageText.row : StageText.chip).copyWith(
            fontSize: wide ? 15 : null,
            height: wide ? 20 / 15 : null,
            fontWeight: FontWeight.w500,
            color: scheme.onSurfaceVariant,
          ),
          focusNode: _host.nodesOf(_id).time,
          onChanged: (text) => _host.writeTime(_id, text),
          onEnter: () => _host.nodesOf(_id).title.requestFocus(),
        ),
        if (_looks.timing && count > 1)
          Text(
            'Gilt für $count Ereignisse',
            style: StageText.small.copyWith(
              fontWeight: FontWeight.w400,
              color: scheme.onSurfaceVariant,
            ),
          ),
      ],
    );
  }

  List<Widget> _words(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final about = StoryBook.cardLabel(_event);
    void write(String field, String text) =>
        _host.desk.editor.updateCard(_id, {field: text});
    return [
      StoryField(
        'title',
        key: ValueKey('event-title-$_id'),
        label: 'Ereignis',
        value: _event.title,
        caption: false,
        hint: 'Was passiert?',
        style: StageText.rowStrong.copyWith(color: scheme.onSurface),
        focusNode: _host.nodesOf(_id).title,
        onChanged: (text) => write('title', text),
        onEnter: () => _host.next(_id),
      ),
      if (_event.text.isNotEmpty || _looks.describing)
        StoryField(
          'text',
          key: ValueKey('event-text-$_id'),
          kind: CardKind.event,
          value: _event.text,
          caption: false,
          about: about,
          hint: 'Wie kam es dazu, und wer weiß davon?',
          style: StoryField.textStyle.copyWith(
            fontSize: 15,
            color: scheme.onSurface,
          ),
          focusNode: _host.nodesOf(_id).text,
          onChanged: (text) => write('text', text),
        ),
      for (final fact in widget.row.facts)
        Padding(
          padding: const EdgeInsets.only(bottom: StageSpace.xs),
          child: Text(
            fact,
            style: StageText.note.copyWith(
              fontStyle: FontStyle.italic,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ),
    ];
  }

  /// Where it can be seen and who has part in it; with the caret in the row
  /// also what else there may be to say.
  Widget _below(BuildContext context) {
    final row = widget.row, open = _looks.open;
    final desk = _host.desk, editor = desk.editor;
    final stacked = _looks.room == RowRoom.stacked;
    final chips = [
      if (row.scene case final scene?)
        RefChip(
          key: const ValueKey('scene'),
          place: scene,
          onTap: () => openRef(context, desk, scene.ref),
          onRemove: open ? () => editor.updateCard(_id, {'scene': ''}) : null,
        ),
      for (final place in row.links)
        RefChip(
          key: ValueKey(place.ref),
          place: place,
          onTap: () => openRef(context, desk, place.ref),
          onRemove: open ? () => editor.unlink(_id, place.ref) : null,
        ),
      if (open) ...[
        if (_event.text.isEmpty && !_looks.describing)
          AddChip(
            'Beschreiben',
            said: 'Beschreibung hinzufügen',
            onTap: () => _host.describe(_id),
          ),
        AddChip(
          'Figur',
          said: 'Figuren verknüpfen',
          onTap: () => _host.pickFigures(_id),
        ),
        if (row.scene == null)
          AddChip(
            'Szene',
            said: 'Szene zuordnen',
            tooltip: 'In welcher Szene man es sieht',
            onTap: () => _host.pickScene(_id),
          ),
        ColorMenu(
          named: true,
          label: 'Farbe des Ereignisses',
          value: _event.color,
          onChanged: (color) => editor.updateCard(_id, {'color': color}),
        ),
      ],
      if (stacked) _menu(),
    ];
    return AnimatedSize(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 140),
      curve: Curves.easeOut,
      alignment: Alignment.topCenter,
      clipBehavior: Clip.none,
      child: SizedBox(
        width: double.infinity,
        child: chips.isEmpty
            ? null
            : Wrap(spacing: StageSpace.s, children: chips),
      ),
    );
  }

  Widget _menu() => MoreMenu(
    tooltip: 'Mehr zu „${StoryBook.cardLabel(_event)}“',
    items: () {
      final place = _host.placeOf(_id);
      return [
        DeskAction(
          Icons.vertical_align_top_rounded,
          'Ereignis davor anlegen',
          () => _host.add(before: _id),
        ),
        DeskAction(
          Icons.vertical_align_bottom_rounded,
          'Ereignis dahinter anlegen',
          () => _host.add(after: _id),
          keys: hasKeyboard ? '$commandKey+Enter' : null,
        ),
        DeskAction(
          Icons.arrow_upward_rounded,
          'Eine Stelle nach vorn',
          place.first ? null : () => _host.step(_id, -1),
          keys: hasKeyboard ? 'Alt+Pfeil hoch' : null,
        ),
        DeskAction(
          Icons.arrow_downward_rounded,
          'Eine Stelle nach hinten',
          place.last ? null : () => _host.step(_id, 1),
          keys: hasKeyboard ? 'Alt+Pfeil runter' : null,
        ),
        DeskAction(
          Icons.low_priority_rounded,
          'Verschieben …',
          place.first && place.last ? null : () => _host.moveTo(_id),
        ),
        if (place.follows)
          DeskAction(
            Icons.schedule_rounded,
            'Eigene Zeit geben',
            () => _host.ownTime(_id),
          ),
        if (place.later)
          DeskAction(
            Icons.schedule_rounded,
            'Gleiche Zeit wie davor',
            () => _host.sameTime(_id),
          ),
        DeskAction(
          Icons.delete_outline_rounded,
          'Löschen',
          () => _host.delete(_id),
          destructive: true,
        ),
      ];
    },
  );
}

/// The place on the line, in the colour of the event: filled when it can be
/// seen on stage, else a ring. Takes the event along, with the mouse at once,
/// with a finger after a moment, as a page is scrolled there as well.
class _Dot extends StatefulWidget {
  const _Dot({
    super.key,
    required this.event,
    required this.onStage,
    required this.onStart,
    required this.onMove,
    required this.onEnd,
  });
  final StoryCard event;
  final bool onStage;
  final VoidCallback onStart, onEnd;
  final ValueChanged<Offset> onMove;

  @override
  State<_Dot> createState() => _DotState();
}

class _DotState extends State<_Dot> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), scheme = theme.colorScheme;
    final color = StoryColor.of(widget.event.color).mark(theme.brightness);
    final dot = MouseRegion(
      cursor: SystemMouseCursors.grab,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: SizedBox.square(
        dimension: RowRoom.dot,
        child: Center(
          child: _hovered
              ? Icon(
                  Icons.drag_indicator_rounded,
                  size: 20,
                  color: scheme.onSurfaceVariant,
                )
              : Container(
                  width: 13,
                  height: 13,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: widget.onStage ? color : null,
                    border: Border.all(color: color, width: 2.5),
                  ),
                ),
        ),
      ),
    );
    void moved(DragUpdateDetails details) =>
        widget.onMove(details.globalPosition);
    final feedback = _Hanging(StoryBook.cardLabel(widget.event));
    return ExcludeSemantics(
      child: hasKeyboard
          ? Draggable<Object>(
              dragAnchorStrategy: pointerDragAnchorStrategy,
              onDragStarted: widget.onStart,
              onDragUpdate: moved,
              onDragEnd: (_) => widget.onEnd(),
              feedback: feedback,
              child: Tooltip(message: 'Ziehen zum Verschieben', child: dot),
            )
          : LongPressDraggable<Object>(
              delay: const Duration(milliseconds: 250),
              dragAnchorStrategy: pointerDragAnchorStrategy,
              onDragStarted: widget.onStart,
              onDragUpdate: moved,
              onDragEnd: (_) => widget.onEnd(),
              feedback: feedback,
              child: dot,
            ),
    );
  }
}

/// What hangs on the finger.
class _Hanging extends StatelessWidget {
  const _Hanging(this.title);
  final String title;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Transform.translate(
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
                Icon(Icons.drag_indicator_rounded, color: scheme.primary),
                const SizedBox(width: StageSpace.s),
                Flexible(
                  child: Text(
                    title,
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
    );
  }
}

/// A tender ground that goes away by itself, for what a link has led to.
class _Lit extends StatelessWidget {
  const _Lit({required this.lit, required this.child});
  final bool lit;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedContainer(
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 300),
    decoration: BoxDecoration(
      borderRadius: StageRadius.controlAll,
      color: Theme.of(
        context,
      ).colorScheme.primary.withValues(alpha: lit ? .1 : 0),
    ),
    child: child,
  );
}

/// Between what was before and the first scene.
class _Curtain extends StatelessWidget {
  const _Curtain({required this.room});
  final RowRoom room;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return CustomPaint(
      painter: LinePainter(x: room.line, color: scheme.outlineVariant),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: StageSpace.m),
        child: Stack(
          alignment: AlignmentDirectional.centerStart,
          children: [
            Positioned.fill(
              left: InlineField.inset,
              right: InlineField.inset,
              child: Center(
                child: Divider(height: 1, color: scheme.outlineVariant),
              ),
            ),
            Padding(
              padding: EdgeInsets.only(left: room.time + RowRoom.dot),
              // Stands on the line, like a word on a ruled page.
              child: ColoredBox(
                color: scheme.surface,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: StageSpace.s,
                    vertical: StageSpace.xs,
                  ),
                  child: Text(
                    'Der Vorhang geht auf',
                    style: StageText.small.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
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

/// The line all events are on; it leaves room for the [dot] of one.
class LinePainter extends CustomPainter {
  const LinePainter({
    required this.x,
    this.from = 0,
    this.dot,
    this.to,
    required this.color,
  });

  /// Between [from] and [to], or down to the end.
  final double x, from;
  final double? dot, to;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2;
    void draw(double from, double to) {
      if (to > from) canvas.drawLine(Offset(x, from), Offset(x, to), paint);
    }

    final end = to ?? size.height, dot = this.dot;
    if (dot == null) return draw(from, end);
    if (from < dot) draw(from, dot - 12);
    draw(dot + 12, end);
  }

  @override
  bool shouldRepaint(LinePainter oldDelegate) =>
      oldDelegate.x != x ||
      oldDelegate.from != from ||
      oldDelegate.dot != dot ||
      oldDelegate.to != to ||
      oldDelegate.color != color;
}

/// Between two rows, where the dragged one goes.
class _DropMark extends CustomPainter {
  const _DropMark({
    required this.before,
    required this.from,
    required this.color,
  });
  final bool before;
  final double from;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final y = before ? 0.0 : size.height;
    canvas.drawLine(
      Offset(from + 8, y),
      Offset(size.width, y),
      Paint()
        ..color = color
        ..strokeWidth = 4
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_DropMark oldDelegate) =>
      oldDelegate.before != before ||
      oldDelegate.from != from ||
      oldDelegate.color != color;
}

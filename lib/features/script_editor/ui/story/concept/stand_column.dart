import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../kit/bleed.dart';
import '../kit/kit.dart';
import 'hidden_hints.dart';
import 'stand.dart';

/// How the play stands: what to do next, how far it is, what is still open
/// and what is worth a look. Everything leads to where it is.
class StandColumn extends StatefulWidget {
  const StandColumn({
    super.key,
    required this.story,
    required this.stand,
    required this.onAsk,
  });
  final StoryDesk story;
  final Stand stand;

  /// Puts the caret into a field about the play.
  final ValueChanged<String> onAsk;

  @override
  State<StandColumn> createState() => _StandColumnState();
}

class _StandColumnState extends State<StandColumn> {
  /// More of them are in the notebook.
  static const _most = 6;

  late HiddenHints _hidden = HiddenHints(widget.story);

  /// Ticked off since the page was opened: they stay where they are, to be
  /// seen and to be taken back.
  final _ticked = <String>{};

  StoryDesk get _story => widget.story;
  StoryBook get _book => widget.stand.book;

  @override
  void didUpdateWidget(StandColumn oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.story != widget.story) _hidden = HiddenHints(widget.story);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!TickerMode.valuesOf(context).enabled) _ticked.clear();
  }

  static StoryArea _areaOf(StoryNext next) => switch (next.kind) {
    NextKind.concept => StoryArea.concept,
    NextKind.figure => StoryArea.figures,
    NextKind.strand || NextKind.beat => StoryArea.strands,
    NextKind.scene || NextKind.write || NextKind.read => StoryArea.scenes,
    NextKind.question || NextKind.task => StoryArea.notebook,
  };

  void _follow(StoryNext next) {
    if (next.kind == NextKind.concept) return widget.onAsk('logline');
    if (next.ref case final ref? when _story.open(ref)) return;
    _story.show(_areaOf(next));
  }

  void _tick(StoryCard task, bool done) {
    if (done) _ticked.add(task.id);
    _story.editor.updateCard(task.id, {'done': done});
  }

  void _hide(StoryHint hint) {
    setState(() => _hidden.hide(hint));
    showUndo(
      ScaffoldMessenger.of(context),
      _story.editor,
      'Hinweis ausgeblendet',
      undo: () => _unhide([hint]),
    );
  }

  void _unhide(List<StoryHint> hints) {
    _hidden.show(hints);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: widget.stand.isEmpty
        ? _otherWays()
        : [..._next(), ..._numbers(), ..._open(), ..._hints()],
  );

  /// Nobody has to begin with a sentence.
  List<Widget> _otherWays() => [
    StorySection(
      'Oder anders anfangen',
      top: 0,
      children: [
        for (final (icon, text, area) in const [
          (Icons.person_outline_rounded, 'Mit einer Figur', StoryArea.figures),
          (Icons.curtains_outlined, 'Mit einer Szene', StoryArea.scenes),
          (Icons.timeline_rounded, 'Mit einem Strang', StoryArea.strands),
          (Icons.sticky_note_2_outlined, 'Mit einer Notiz', StoryArea.notebook),
        ])
          if (area == StoryArea.scenes || _story.editor.opens(area))
            _Way(mark: Icon(icon), text: text, onTap: () => _story.show(area)),
      ],
    ),
  ];

  List<Widget> _next() {
    final next = widget.stand.progress.next, area = _areaOf(next);
    // Whether there are strands or characters nobody may say here.
    if (area != StoryArea.scenes && !_story.editor.opens(area)) return const [];
    return [
      StorySection(
        'Als Nächstes',
        top: 0,
        children: [
          _Way(
            text: next.text,
            end: const Icon(Icons.arrow_forward_rounded),
            onTap: () => _follow(next),
          ),
        ],
      ),
    ];
  }

  List<Widget> _numbers() {
    final stand = widget.stand;
    final lines = [
      for (final (caption, text, go) in [
        ('Szenen', stand.scenes, () => _story.show(StoryArea.scenes)),
        ('Dauer', stand.time, () => widget.onAsk('minutes')),
        ('Schritte', stand.beats, () => _story.show(StoryArea.strands)),
        ('Figuren', stand.figures, () => _story.show(StoryArea.figures)),
      ])
        if (text != null) _Way(caption: caption, text: text, onTap: go),
    ];
    return [
      if (lines.isNotEmpty) StorySection('Stand des Stücks', children: lines),
    ];
  }

  List<Widget> _open() {
    final progress = widget.stand.progress;
    final questions = progress.questions;
    final tasks = [
      for (final page in _book.pages)
        if (page.state == 'task' && (!page.done || _ticked.contains(page.id)))
          page,
    ];
    return [
      if (questions.isNotEmpty)
        StorySection(
          'Offene Fragen',
          count: questions.length,
          children: [
            for (final page in questions.take(_most))
              _Way(
                key: ValueKey(page.id),
                mark: choiceMark('state', 'question'),
                text: StoryBook.cardLabel(page),
                onTap: () => _story.open(cardRef(page.id)),
              ),
            if (questions.length > _most) _more(questions.length - _most),
          ],
        ),
      if (tasks.isNotEmpty)
        StorySection(
          'Aufgaben',
          count: progress.tasks.length,
          children: [
            for (final page in tasks.take(_most + _ticked.length))
              _Way(
                key: ValueKey(page.id),
                text: StoryBook.cardLabel(page),
                done: page.done,
                onDone: (done) => _tick(page, done),
                onTap: () => _story.open(cardRef(page.id)),
              ),
            if (tasks.length > _most + _ticked.length)
              _more(tasks.length - _most - _ticked.length),
          ],
        ),
    ];
  }

  Widget _more(int count) => _Way(
    mark: const SizedBox.shrink(),
    text: count == 1
        ? 'Eine weitere im Notizbuch'
        : '$count weitere im Notizbuch',
    quiet: true,
    onTap: () => _story.show(StoryArea.notebook),
  );

  List<Widget> _hints() {
    final all = widget.stand.hints;
    final hints = [
      for (final hint in all)
        if (!_hidden.contains(hint)) hint,
    ];
    final hidden = [
      for (final hint in all)
        if (_hidden.contains(hint)) hint,
    ];
    if (all.isEmpty) return const [];
    return [
      StorySection(
        'Was auffällt',
        note: hints.isEmpty
            ? null
            : 'Nur Beobachtungen. Vielleicht ist es genau so gewollt.',
        children: [
          for (final hint in hints)
            _Way(
              key: ValueKey(hint.kind),
              text: hint.text,
              onHide: () => _hide(hint),
              onTap: () => _story.open(hint.ref),
            ),
          if (hidden.isNotEmpty)
            _Way(
              text: hidden.length == 1
                  ? 'Einen ausgeblendeten Hinweis wieder zeigen'
                  : '${hidden.length} ausgeblendete Hinweise wieder zeigen',
              quiet: true,
              onTap: () => _unhide(hidden),
            ),
        ],
      ),
    ];
  }
}

/// One line of the column that leads somewhere. Its ground reaches beyond
/// the text, like that of a field.
class _Way extends StatelessWidget {
  const _Way({
    super.key,
    required this.text,
    required this.onTap,
    this.caption,
    this.mark,
    this.end,
    this.done,
    this.onDone,
    this.onHide,
    this.quiet = false,
  });
  final String text;
  final VoidCallback onTap;

  /// Small above the text, like that of a field.
  final String? caption;

  /// Before and behind the text; they only decorate.
  final Widget? mark, end;

  /// Of a task: whether it is ticked off, with the box to do so.
  final bool? done;
  final ValueChanged<bool>? onDone;

  /// Shows a cross that takes the line away.
  final VoidCallback? onHide;

  /// Rather a tool than something to read.
  final bool quiet;

  /// What a finger needs, and how far the ground reaches beyond the text.
  static const _target = 44.0, _reach = InlineField.inset;

  /// Of a mark or box: the part beyond the edge does not take a tap.
  static const _slot = _target + _reach;

  /// Beside what one writes it steps back a little.
  static final _style = StageText.button.copyWith(
    height: 1.4,
    fontWeight: FontWeight.w400,
  );

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final faint = scheme.onSurfaceVariant, ticked = done ?? false;
    final style = quiet ? StageText.note : _style;
    // Large text needs the width, and what only decorates makes way.
    final large = StageText.isLarge(context);
    final slot = mark != null && !large;
    // A box or cross stands beside the first line.
    final line = MediaQuery.textScalerOf(context).scale(style.fontSize!);
    final above = slot || onDone != null || onHide != null
        ? math.max(6.0, (_target - line * style.height!) / 2)
        : 6.0;
    Widget sign(Widget icon, Color color) => ExcludeSemantics(
      child: IconTheme.merge(
        data: IconThemeData(size: 20, color: color),
        child: icon,
      ),
    );
    final words = Text(
      text,
      style: style.copyWith(
        color: quiet || ticked ? faint : scheme.onSurface,
        decoration: ticked ? TextDecoration.lineThrough : null,
      ),
    );
    final way = Semantics(
      container: true,
      button: true,
      label: [?caption, text].join(': '),
      onTap: onTap,
      excludeSemantics: true,
      child: InkWell(
        borderRadius: const BorderRadius.all(Radius.circular(8)),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: _target),
          child: Row(
            crossAxisAlignment: slot
                ? CrossAxisAlignment.start
                : CrossAxisAlignment.center,
            children: [
              if (slot)
                SizedBox(
                  width: _slot,
                  height: _target,
                  child: sign(mark!, faint),
                ),
              Expanded(
                child: Padding(
                  padding: EdgeInsetsDirectional.fromSTEB(
                    slot || onDone != null ? 0 : _reach,
                    above,
                    _reach,
                    above,
                  ),
                  child: caption == null
                      ? words
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              caption!,
                              style: StoryField.captionStyle.copyWith(
                                color: faint,
                              ),
                            ),
                            const SizedBox(height: 2),
                            words,
                          ],
                        ),
                ),
              ),
              if (end case final end? when !large)
                Padding(
                  padding: const EdgeInsetsDirectional.only(
                    start: StageSpace.xs,
                    end: _reach,
                  ),
                  child: sign(end, scheme.primary),
                ),
            ],
          ),
        ),
      ),
    );
    return Bleed(
      by: const EdgeInsets.symmetric(horizontal: _reach),
      child: onDone == null && onHide == null
          ? way
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (onDone case final onDone?)
                  SizedBox(
                    width: _slot,
                    height: _target,
                    child: DoneBox(
                      done: ticked,
                      label: 'Erledigt: $text',
                      onChanged: onDone,
                    ),
                  ),
                Expanded(child: way),
                if (onHide case final onHide?)
                  IconButton(
                    tooltip: 'Hinweis ausblenden',
                    constraints: const BoxConstraints.tightFor(
                      width: _target,
                      height: _target,
                    ),
                    onPressed: onHide,
                    icon: Icon(Icons.close_rounded, size: 18, color: faint),
                  ),
              ],
            ),
    );
  }
}

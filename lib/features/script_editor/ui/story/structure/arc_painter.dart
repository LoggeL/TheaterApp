import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import '../kit/kit.dart';
import 'arc_geometry.dart';
import 'structure_plan.dart';

/// The colours and letters of the arc.
@immutable
class ArcLook {
  ArcLook.of(BuildContext context, {required this.scaler})
    : _scheme = Theme.of(context).colorScheme,
      brightness = Theme.of(context).brightness,
      small = DefaultTextStyle.of(
        context,
      ).style.merge(StageText.small).copyWith(fontWeight: FontWeight.w500);
  final ColorScheme _scheme;
  final Brightness brightness;
  final TextStyle small;

  /// The arc grows a little with the text; its list below grows with it all.
  final TextScaler scaler;

  /// The arc is in ink: the colours below it are those of the strands.
  Color get line => _scheme.onSurface;
  Color get accent => _scheme.primary;
  Color get ground => _scheme.surface;
  Color get text => _scheme.onSurface;
  Color get quiet => _scheme.onSurfaceVariant;
  Color get grid => _scheme.onSurface.withValues(alpha: .08);
  Color get border => _scheme.onSurface.withValues(alpha: .24);
  Color get chosen => _scheme.onSurface.withValues(alpha: .06);
  Color get wash => _scheme.onSurface.withValues(alpha: .07);
  Color get washEdge => _scheme.onSurfaceVariant.withValues(alpha: .5);

  /// How high a line of [small] is.
  double get lineHeight => scaler.scale(small.fontSize!) * small.height!;

  @override
  bool operator ==(Object other) =>
      other is ArcLook &&
      other._scheme == _scheme &&
      other.small == small &&
      other.scaler == scaler;
  @override
  int get hashCode => Object.hash(_scheme, small, scaler);
}

/// An act as it is drawn, also while its beginning is being dragged.
typedef ArcSpan = ({String? id, String name, int from, int to});

/// The arc of the play: the acts above it, a dot per scene, softly behind it
/// what the chosen structure expects, and the steps of a strand below.
class ArcPainter extends CustomPainter {
  ArcPainter({
    required this.plan,
    required this.geometry,
    required this.look,
    required this.levels,
    required this.spans,
    required this.lanes,
    this.laneColor = '',
    this.chosen,
    this.act,
    this.hover,
    this.focused = false,
    this.handles = false,
    this.grabbed,
    required this.view,
    required this.onLevel,
    required this.onFocus,
  }) : super(repaint: view);
  final StructurePlan plan;
  final ArcGeometry geometry;
  final ArcLook look;

  /// By scene, with the one being dragged.
  final List<int?> levels;
  final List<ArcSpan> spans;

  /// The steps below, by scene.
  final List<List<StoryCard>> lanes;

  /// The `color` of their strand.
  final String laneColor;
  final int? chosen, hover;

  /// The chosen act, and the one whose beginning is being dragged.
  final String? act, grabbed;
  final bool focused;

  /// Whether the beginnings of acts can be dragged.
  final bool handles;

  /// How far it is scrolled; the name of an act stays in sight.
  final ScrollController view;

  /// For a screen reader, by scene.
  final void Function(int scene, int? level) onLevel;
  final void Function(int scene) onFocus;

  static const _dot = 4.5;

  TextPainter _words(
    String text,
    Color color, {
    double max = double.infinity,
    FontWeight? weight,
  }) => TextPainter(
    text: TextSpan(
      text: text,
      style: look.small.copyWith(color: color, fontWeight: weight),
    ),
    textDirection: TextDirection.ltr,
    textScaler: look.scaler,
    maxLines: 1,
    ellipsis: '…',
  )..layout(maxWidth: math.max(0.0, max));

  @override
  void paint(Canvas canvas, Size size) {
    final g = geometry;
    final hairline = Paint()
      ..color = look.grid
      ..strokeWidth = 1;
    for (var level = 1; level <= 5; level++) {
      final y = g.yOf(level).roundToDouble() + .5;
      canvas.drawLine(Offset(0, y), Offset(g.width, y), hairline);
    }
    if (chosen case final scene?) {
      canvas.drawRRect(
        RRect.fromLTRBR(
          g.edges[scene],
          g.strip + 2,
          g.edges[scene + 1],
          g.numbers + g.line + 4,
          const Radius.circular(6),
        ),
        Paint()..color = look.chosen,
      );
    }
    _expected(canvas);
    _acts(canvas);
    _line(canvas);
    _dots(canvas);
    _numbers(canvas);
    _steps(canvas);
  }

  /// From one edge to the other, although the scenes stand inside.
  void _expected(Canvas canvas) {
    final g = geometry;
    if (g.count == 0 || plan.scenes.first.expected == null) return;
    final xs = <double>[], ys = <double>[];
    void add(double x, int scene) {
      xs.add(x);
      ys.add(g.yOf(plan.scenes[scene].expected));
    }

    add(0, 0);
    for (var i = 0; i < g.count; i++) {
      add(g.centerOf(i), i);
    }
    add(g.width, g.count - 1);
    final edge = _soft(xs, ys, slopesOf(xs, ys), 0, xs.length - 1);
    canvas.drawPath(
      Path.from(edge)
        ..lineTo(g.width, g.yOf(1))
        ..lineTo(0, g.yOf(1))
        ..close(),
      Paint()..color = look.wash,
    );
    canvas.drawPath(
      edge,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = look.washEdge,
    );
  }

  static Path _soft(
    List<double> xs,
    List<double> ys,
    List<double> slopes,
    int from,
    int to,
  ) {
    final path = Path()..moveTo(xs[from], ys[from]);
    for (var i = from; i < to; i++) {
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
    return path;
  }

  void _acts(Canvas canvas) {
    final g = geometry;
    final left = view.hasClients ? view.offset : 0.0;
    for (final span in spans) {
      if (span.to <= span.from) continue;
      final from = g.edges[span.from], to = g.edges[span.to];
      if (span.id != null && span.id == act) {
        canvas.drawRRect(
          RRect.fromLTRBR(
            from + 1,
            1,
            to - 1,
            g.strip - 3,
            const Radius.circular(6),
          ),
          Paint()..color = look.chosen,
        );
      }
      if (span.from > 0) {
        final held = span.id != null && span.id == grabbed;
        final x = from.roundToDouble();
        canvas.drawLine(
          Offset(x, g.strip),
          Offset(x, g.numbers + g.line),
          Paint()
            ..color = held ? look.accent : look.border
            ..strokeWidth = held ? 2 : 1,
        );
        if (span.id != null) {
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromCenter(
                center: Offset(x, (g.strip - 2) / 2),
                width: handles ? 3 : 1,
                height: handles ? g.line : g.strip,
              ),
              const Radius.circular(2),
            ),
            Paint()
              ..color = held
                  ? look.accent
                  : handles
                  ? look.quiet
                  : look.border,
          );
        }
      }
      const pad = 8.0;
      final start = math.max(from, math.min(left, to - 40)) + pad;
      final room = to - start - pad;
      if (room < 14) continue;
      final name = _words(
        span.name,
        span.id == null ? look.quiet : look.text,
        max: room,
        weight: span.id == null ? FontWeight.w400 : FontWeight.w700,
      );
      name.paint(canvas, Offset(start, (g.strip - 2 - name.height) / 2));
      name.dispose();
    }
  }

  void _line(Canvas canvas) {
    final g = geometry;
    final said = [
      for (final (i, level) in levels.indexed)
        if (level != null) i,
    ];
    if (said.length < 2) return;
    final xs = [for (final i in said) g.centerOf(i)],
        ys = [for (final i in said) g.yOf(levels[i])];
    final slopes = slopesOf(xs, ys);
    for (var i = 0; i + 1 < said.length; i++) {
      // Across scenes that are open it is only a guess.
      final sure = said[i + 1] == said[i] + 1;
      canvas.drawPath(
        _soft(xs, ys, slopes, i, i + 1),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = sure ? 2 : 1.5
          ..color = sure ? look.line : look.line.withValues(alpha: .4),
      );
    }
  }

  void _dots(Canvas canvas) {
    final g = geometry;
    final ground = Paint()..color = look.ground;
    for (final (i, level) in levels.indexed) {
      final center = Offset(g.centerOf(i), g.yOf(level));
      final large = i == chosen;
      final size = large ? 7.0 : _dot;
      if (large && focused) {
        canvas.drawCircle(
          center,
          size + 5,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2
            ..color = look.accent,
        );
      }
      canvas.drawCircle(center, size + 2, ground);
      if (level != null) {
        canvas.drawCircle(
          center,
          size,
          Paint()..color = large ? look.accent : look.line,
        );
        continue;
      }
      canvas.drawCircle(
        center,
        size - .75,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = i == hover || large ? 2 : 1.5
          ..color = large ? look.accent : look.quiet,
      );
    }
    if (hover case final scene? when scene != chosen) {
      canvas.drawCircle(
        Offset(g.centerOf(scene), g.yOf(levels[scene])),
        9,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = look.quiet,
      );
    }
  }

  /// As many as there is room for.
  void _numbers(Canvas canvas) {
    final g = geometry;
    var free = 0.0;
    TextPainter? own;
    double leftOf(int scene, TextPainter words) =>
        (g.centerOf(scene) - words.width / 2).clamp(
          0.0,
          math.max(0.0, g.width - words.width),
        );
    ({double from, double to})? taken;
    if (chosen case final scene?) {
      own = _words(
        plan.scenes[scene].scene.number.trim(),
        look.text,
        max: 80,
        weight: FontWeight.w700,
      );
      final left = leftOf(scene, own);
      own.paint(canvas, Offset(left, g.numbers));
      taken = (from: left - 6, to: left + own.width + 6);
    }
    for (final scene in plan.scenes) {
      if (scene.index == chosen) continue;
      final number = _words(scene.scene.number.trim(), look.quiet, max: 80);
      final left = leftOf(scene.index, number), right = left + number.width;
      final clear =
          taken == null || right < taken.from || left > taken.to || own == null;
      if (number.width > 0 && left >= free && clear) {
        number.paint(canvas, Offset(left, g.numbers));
        free = right + 8;
      }
      number.dispose();
    }
    own?.dispose();
  }

  /// A mark right below the scene, and its title as far as the next one. With
  /// little room for most of them the marks have to do.
  void _steps(Canvas canvas) {
    final g = geometry;
    if (g.lanes == 0) return;
    final color = StoryColor.of(laneColor).mark(look.brightness);
    final marks =
        <({StoryCard beat, double x, double y, double room, int more})>[];
    for (var row = 0; row < g.lanes; row++) {
      var end = g.width;
      for (var scene = lanes.length - 1; scene >= 0; scene--) {
        final beats = lanes[scene];
        if (row >= beats.length) continue;
        final x = g.centerOf(scene);
        marks.add((
          beat: beats[row],
          x: x,
          y: g.laneTop + g.laneHeight * (row + .5),
          room: end - x - 12 - (end == g.width ? 0 : 14),
          more: row == g.lanes - 1 ? beats.length - g.lanes : 0,
        ));
        end = x;
      }
    }
    final named = marks.where((m) => m.room >= 56).length * 2 >= marks.length;
    for (final (:beat, :x, :y, :room, :more) in marks) {
      _mark(canvas, Offset(x, y), beat, color);
      if (!named || room < 30) continue;
      final words = _words(
        [StoryBook.cardLabel(beat), if (more > 0) 'und $more mehr'].join(' '),
        look.text,
        max: room,
        weight: FontWeight.w400,
      );
      words
        ..paint(canvas, Offset(x + 12, y - words.height / 2))
        ..dispose();
    }
  }

  /// Turning points stand out by their shape as well.
  void _mark(Canvas canvas, Offset center, StoryCard beat, Color color) {
    final fill = Paint()..color = color;
    if (beat['step'] == 'climax' || beat['step'] == 'turn') {
      canvas
        ..save()
        ..translate(center.dx, center.dy)
        ..rotate(math.pi / 4)
        ..drawRect(
          Rect.fromCenter(center: Offset.zero, width: 8, height: 8),
          fill,
        )
        ..restore();
    } else {
      canvas.drawCircle(center, 4, fill);
    }
  }

  @override
  bool shouldRepaint(ArcPainter old) =>
      old.plan != plan ||
      old.geometry != geometry ||
      old.look != look ||
      old.levels != levels ||
      old.spans != spans ||
      old.lanes != lanes ||
      old.laneColor != laneColor ||
      old.chosen != chosen ||
      old.hover != hover ||
      old.act != act ||
      old.grabbed != grabbed ||
      old.focused != focused ||
      old.handles != handles;

  /// A list: every scene with its level, which can be turned up and down.
  @override
  SemanticsBuilderCallback get semanticsBuilder =>
      (size) => [
        for (final scene in plan.scenes)
          CustomPainterSemantics(
            key: ValueKey(scene.id),
            rect: Rect.fromLTRB(
              geometry.edges[scene.index],
              geometry.strip,
              geometry.edges[scene.index + 1],
              size.height,
            ),
            properties: _said(scene),
          ),
      ];

  SemanticsProperties _said(ArcScene scene) {
    final level = scene.level, choices = choicesOf('level');
    String word(int? level) => choices[level == null ? '' : '$level']!;
    final act = plan.actAt(scene.index);
    return SemanticsProperties(
      label: [
        scene.name,
        if (act != null && act.from == scene.index && act.card != null)
          'hier beginnt ${act.name}',
        for (final beat in lanes[scene.index])
          '${beatSteps[beat['step']] ?? 'Schritt'}: '
              '${StoryBook.cardLabel(beat)}',
      ].join(', '),
      value: word(level),
      selected: scene.index == chosen,
      sortKey: OrdinalSortKey(scene.index.toDouble()),
      textDirection: TextDirection.ltr,
      increasedValue: level == 5 ? null : word((level ?? 0) + 1),
      onIncrease: level == 5
          ? null
          : () => onLevel(scene.index, (level ?? 0) + 1),
      decreasedValue: level == null
          ? null
          : word(level == 1 ? null : level - 1),
      onDecrease: level == null
          ? null
          : () => onLevel(scene.index, level == 1 ? null : level - 1),
      onDidGainAccessibilityFocus: () => onFocus(scene.index),
    );
  }

  @override
  bool shouldRebuildSemantics(ArcPainter oldDelegate) =>
      oldDelegate.plan != plan ||
      oldDelegate.geometry != geometry ||
      oldDelegate.lanes != lanes ||
      oldDelegate.chosen != chosen;
}

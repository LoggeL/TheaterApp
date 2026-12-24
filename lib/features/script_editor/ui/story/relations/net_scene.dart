import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../kit/kit.dart';
import 'relation_actions.dart';

/// How much one character or line stands out.
enum NetTone { plain, chosen, near, far }

/// A character in the net, with the box around its name.
class NetNode {
  NetNode._(this.figure, this.size, this.style, this.tone, this.oneLine);
  final Figure figure;
  final Size size;
  final TextStyle style;
  final NetTone tone;

  /// A name with a word too long for the box ends in dots.
  final bool oneLine;
  String get ref => figure.ref;
}

/// A line in the net with its words, which are set but not placed when there
/// is no room for them.
class NetEdge {
  NetEdge._(this.a, this.b, this.line, {this.bond, required this.tone});

  /// The indexes of the two.
  final int a, b;

  /// As it runs once everybody stands in their place.
  final NetLine line;

  /// Null when this is only a hint: on stage together, nothing said.
  final Bond? bond;
  final NetTone tone;
  TextPainter? words;

  /// Where [words] stand: relative to the middle between both.
  Rect? place;
}

/// Everything there is to see in the net: where who stands, which way the
/// lines take, and which words have room.
class NetScene {
  NetScene._(this.nodes, this.edges, this.layout, this.many);
  final List<NetNode> nodes;
  final List<NetEdge> edges;
  final NetLayout layout;

  /// Too many for words on every line.
  final bool many;

  /// Up to this many connected characters all words are shown.
  static const wordy = 15;

  /// The largest box of a name, and the way from one to the next.
  static Size seatOf(bool tall) => Size(tall ? 128 : 150, 52);
  static Size _stepOf(bool tall) =>
      tall ? const Size(168, 124) : const Size(232, 116);

  static const _padding = Offset(13, 8);

  factory NetScene.of(
    BuildContext context, {
    required StoryBook book,
    required List<Bond> bonds,
    SharedStage? shared,
    required bool tall,
    Figure? figure,
    Bond? bond,
    NetScene? last,
  }) {
    final figures = book.figures;
    final index = Map<Figure, int>.identity()
      ..addEntries([for (final (i, f) in figures.indexed) MapEntry(f, i)]);
    final byRef = {for (final (i, f) in figures.indexed) f.ref: i};
    final scale = MediaQuery.textScalerOf(context).scale(10) / 10;

    final near = <int>{
      if (bond != null) ...[index[bond.first]!, index[bond.second]!],
      if (figure != null && bond == null)
        for (final b in bonds)
          if (b.has(figure)) index[b.other(figure)]!,
    };
    final centre = figure == null || bond != null ? null : index[figure];
    final focused = bond != null || centre != null;

    final seat = seatOf(tall) * scale;
    final nodes = <NetNode>[
      for (final (i, f) in figures.indexed)
        _node(
          context,
          f,
          seat,
          !focused
              ? NetTone.plain
              : i == centre
              ? NetTone.chosen
              : near.contains(i)
              ? NetTone.near
              : NetTone.far,
        ),
    ];

    final links = [for (final b in bonds) (index[b.first]!, index[b.second]!)];
    final many =
        {
          for (final (a, b) in links) ...[a, b],
        }.length >
        wordy;
    final layout = last != null && last._sameNet(figures, links, tall, scale)
        ? last.layout
        : NetLayout.of(
            count: figures.length,
            links: links,
            step: _stepOf(tall) * scale,
            seat: seat,
            // Without the words there is no need for so much room.
            pack: many ? Offset(tall ? .86 : .8, .78) : const Offset(1, 1),
            tall: tall,
          );
    final spots = layout.spots;
    final boxes = [
      for (final (i, spot) in spots.indexed)
        Rect.fromCenter(
          center: spot,
          width: nodes[i].size.width,
          height: nodes[i].size.height,
        ),
    ];

    final twins = <(int, int), int>{};
    NetLine way(int a, int b) {
      final pair = a < b ? (a, b) : (b, a);
      final before = twins[pair] = (twins[pair] ?? -1) + 1;
      return NetLine.around(
        spots[pair.$1],
        spots[pair.$2],
        [
          for (final (i, box) in boxes.indexed)
            if (i != a && i != b) box.inflate(5),
        ],
        least: (before + 1) ~/ 2 * 34.0 * (before.isOdd ? 1 : -1),
      );
    }

    final scheme = Theme.of(context).colorScheme;
    final brightness = Theme.of(context).brightness;
    TextPainter? wordsOf(String text, Color color) {
      if (text.isEmpty) return null;
      final style = DefaultTextStyle.of(context).style.merge(
        StageText.small.copyWith(color: color, fontWeight: FontWeight.w500),
      );
      final painter = TextPainter(
        text: TextSpan(text: text, style: style),
        textAlign: TextAlign.center,
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: 2,
        ellipsis: '…',
      );
      var room = (tall ? 104.0 : 120.0) * scale;
      for (final word in text.split(RegExp(r'[\s\-–/]+'))) {
        room = math.max(room, WholeWords.lineWidth(context, word, style));
      }
      return painter..layout(maxWidth: math.min(room, 160 * scale));
    }

    final edges = <NetEdge>[
      for (final b in bonds)
        () {
          final x = index[b.first]!, y = index[b.second]!;
          final chosen = bond != null
              ? identical(b.card, bond.card)
              : centre != null && (x == centre || y == centre);
          final edge = NetEdge._(
            math.min(x, y),
            math.max(x, y),
            way(x, y),
            bond: b,
            tone: !focused
                ? NetTone.plain
                : chosen
                ? NetTone.chosen
                : NetTone.far,
          );
          edge.words = chosen || !many
              ? wordsOf(b.title, StoryColor.of(b.card.color).ink(brightness))
              : null;
          return edge;
        }(),
    ];
    Size? room(NetEdge edge) => edge.words == null
        ? null
        : Size(edge.words!.width + 10, edge.words!.height + 4);
    void place(Iterable<NetEdge> some, Iterable<Rect> taken) {
      final list = [...some];
      final places = placeWords(
        [for (final edge in list) edge.line],
        [for (final edge in list) room(edge)],
        boxes,
        taken: taken,
      );
      for (final (i, edge) in list.indexed) {
        edge.place = places[i];
      }
    }

    // Also with somebody chosen the words stay where they are without.
    if (!many) place(edges, const []);
    if (focused) {
      final own = [
        for (final edge in edges)
          if (edge.tone == NetTone.chosen) edge,
      ];
      place(own.where((edge) => edge.place == null), [
        for (final edge in own) ?edge.place,
      ]);
    }

    if (shared != null && bond == null) {
      final known = {for (final edge in edges) (edge.a, edge.b)};
      final found = <(int, int, int)>[];
      for (final (i, f) in figures.indexed) {
        if (centre != null && i != centre) continue;
        for (final (ref, count) in shared.partnersOf(f.ref)) {
          final k = byRef[ref]!;
          if (centre == null && k < i) continue;
          // Once in one scene says little, unless one asks for somebody.
          if (centre == null && count < 2) continue;
          final pair = i < k ? (i, k) : (k, i);
          if (!known.contains(pair)) found.add((count, pair.$1, pair.$2));
        }
      }
      found.sort((a, b) {
        final count = b.$1.compareTo(a.$1);
        if (count != 0) return count;
        return a.$2 != b.$2 ? a.$2.compareTo(b.$2) : a.$3.compareTo(b.$3);
      });
      final hints = [
        for (final (count, a, b) in found.take(5))
          NetEdge._(a, b, way(a, b), tone: NetTone.far)
            ..words = centre != null && !many && count > 1
                ? wordsOf(scenesWord(count), scheme.onSurfaceVariant)
                : null,
      ];
      place(hints, [
        for (final edge in edges)
          if (edge.tone == NetTone.chosen) ?edge.place,
      ]);
      edges.addAll(hints);
    }
    return NetScene._(nodes, edges, layout, many)
      .._links = links
      .._tall = tall
      .._scale = scale;
  }

  late final List<(int, int)> _links;
  late final bool _tall;
  late final double _scale;

  bool _sameNet(
    List<Figure> figures,
    List<(int, int)> links,
    bool tall,
    double scale,
  ) =>
      nodes.length == figures.length &&
      _tall == tall &&
      _scale == scale &&
      _links.length == links.length &&
      _links.indexed.every((e) => e.$2 == links[e.$1]);

  static NetNode _node(
    BuildContext context,
    Figure figure,
    Size seat,
    NetTone tone,
  ) {
    final scaler = MediaQuery.textScalerOf(context);
    final base = switch (figure.weight) {
      'main' => StageText.section.copyWith(fontWeight: FontWeight.w900),
      'small' => StageText.note.copyWith(fontWeight: FontWeight.w500),
      _ => StageText.row.copyWith(fontSize: 15, fontWeight: FontWeight.w700),
    };
    final name = nameOf(figure);
    final room = seat.width - _padding.dx * 2;
    var longest = 0.0;
    for (final word in name.split(RegExp(r'[\s\-–/]+'))) {
      longest = math.max(longest, WholeWords.lineWidth(context, word, base));
    }
    longest = scaler.scale(longest) + 1;
    final shrink = longest <= room ? 1.0 : math.max(.72, room / longest);
    final oneLine = longest * shrink > room + .5;
    final style = shrink == 1
        ? base
        : base.copyWith(fontSize: base.fontSize! * shrink);
    final text = TextPainter(
      text: TextSpan(
        text: name,
        style: DefaultTextStyle.of(context).style.merge(style),
      ),
      textDirection: Directionality.of(context),
      textScaler: scaler,
      maxLines: oneLine ? 1 : 2,
      ellipsis: '…',
    )..layout(maxWidth: room);
    // Rounded up, so that the same text breaks the same way in its box.
    final size = Size(
      math.max(48, text.width.ceilToDouble() + 1 + _padding.dx * 2),
      math.min(text.height.ceilToDouble() + _padding.dy * 2, seat.height * 1.2),
    );
    text.dispose();
    return NetNode._(figure, size, style, tone, oneLine);
  }

  void dispose() {
    for (final edge in edges) {
      edge.words?.dispose();
    }
  }
}

/// Draws the lines, and what is pulled from one character to the next.
class NetPainter extends CustomPainter {
  NetPainter({
    required this.scene,
    required this.spotOf,
    required this.wordsShown,
    required this.pull,
    required this.scheme,
    required this.brightness,
    required super.repaint,
  });
  final NetScene scene;

  /// Where one stands right now, while they move to their places.
  final Offset Function(int index) spotOf;

  /// False where the net is too small to read them.
  final bool Function() wordsShown;
  final NetPull? Function() pull;
  final ColorScheme scheme;
  final Brightness brightness;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.translate(-scene.layout.bounds.left, -scene.layout.bounds.top);
    final edges = [...scene.edges]
      ..sort((a, b) => _depth(a).compareTo(_depth(b)));
    for (final edge in edges) {
      _line(canvas, edge);
    }
    final small = !wordsShown();
    for (final edge in edges) {
      // Of those in the background only the hints speak.
      if (edge.tone == NetTone.far && edge.bond != null) continue;
      if (small && edge.tone != NetTone.chosen) continue;
      _words(canvas, edge);
    }
    if (pull() case final pull?) _pull(canvas, pull);
  }

  static int _depth(NetEdge edge) => edge.bond == null
      ? 0
      : edge.tone == NetTone.far
      ? 1
      : edge.tone == NetTone.chosen
      ? 3
      : 2;

  NetLine _now(NetEdge edge) =>
      NetLine(spotOf(edge.a), spotOf(edge.b), edge.line.bend);

  void _line(Canvas canvas, NetEdge edge) {
    final line = _now(edge), pull = line.pull;
    final path = Path()
      ..moveTo(line.a.dx, line.a.dy)
      ..quadraticBezierTo(pull.dx, pull.dy, line.b.dx, line.b.dy);
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    final bond = edge.bond;
    if (bond == null) {
      pen
        ..strokeWidth = 1
        ..color = scheme.onSurface.withValues(alpha: .24);
      final dashes = Path();
      for (final metric in path.computeMetrics()) {
        for (var at = 0.0; at < metric.length; at += 8) {
          dashes.addPath(metric.extractPath(at, at + 3), Offset.zero);
        }
      }
      canvas.drawPath(dashes, pen);
      return;
    }
    final color = StoryColor.of(bond.card.color).mark(brightness);
    pen
      ..strokeWidth = edge.tone == NetTone.chosen ? 3 : 1.75
      ..color = edge.tone == NetTone.far ? color.withValues(alpha: .25) : color;
    canvas.drawPath(path, pen);
  }

  void _words(Canvas canvas, NetEdge edge) {
    final words = edge.words, place = edge.place;
    if (words == null || place == null) return;
    final line = _now(edge);
    final box = place.shift(
      (line.a + line.b) / 2 - (edge.line.a + edge.line.b) / 2,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(box, const Radius.circular(6)),
      Paint()..color = scheme.surface,
    );
    words.paint(canvas, box.center - Offset(words.width / 2, words.height / 2));
  }

  void _pull(Canvas canvas, NetPull pull) {
    final from = spotOf(pull.from);
    final over = pull.over;
    final to = over == null ? pull.to : spotOf(over);
    canvas.drawLine(
      from,
      to,
      Paint()
        ..strokeWidth = 2.5
        ..strokeCap = StrokeCap.round
        ..color = scheme.primary,
    );
    if (over == null) {
      canvas.drawCircle(to, 5, Paint()..color = scheme.primary);
      return;
    }
    final size = scene.nodes[over].size;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: to,
          width: size.width + 10,
          height: size.height + 10,
        ),
        const Radius.circular(StageRadius.control + 4),
      ),
      Paint()..color = scheme.primary,
    );
  }

  @override
  bool shouldRepaint(NetPainter oldDelegate) =>
      !identical(scene, oldDelegate.scene) ||
      brightness != oldDelegate.brightness;
}

/// A line that follows the finger from one character to the next.
class NetPull {
  const NetPull(this.from, this.to, [this.over]);
  final int from;
  final Offset to;

  /// Who is below the finger.
  final int? over;
}

import 'dart:math' as math;
import 'dart:ui' show Offset, Rect, Size;

import 'story_book.dart';

/// What two characters are to each other: a card of [CardKind.relation] with
/// both of them still there.
class Bond {
  const Bond(this.card, this.first, this.second);
  final StoryCard card;

  /// `text` of the card is what [first] sees in [second], `back` the other
  /// way round.
  final Figure first, second;

  String get title => card.title.trim();
  bool has(Figure figure) =>
      identical(figure, first) || identical(figure, second);
  Figure other(Figure figure) => identical(figure, first) ? second : first;

  /// The field that says what the other one is for [figure].
  String viewOf(Figure figure) => identical(figure, first) ? 'text' : 'back';
}

/// All of them, in the order they were made.
List<Bond> bondsOf(StoryBook book) => [
  for (final card in book.relations) ?bondOf(book, card),
];

/// Null when one of the two is gone, or both have become one.
Bond? bondOf(StoryBook book, StoryCard? card) {
  if (card == null || card.kind != CardKind.relation) return null;
  Figure? first;
  for (final ref in card.links) {
    final figure = book.figure(ref);
    if (figure == null || identical(figure, first)) continue;
    if (first != null) return Bond(card, first, figure);
    first = figure;
  }
  return null;
}

/// What is written about two characters, whoever comes first in it.
Bond? bondBetween(StoryBook book, String a, String b) {
  final one = book.figure(a), two = book.figure(b);
  if (one == null || two == null) return null;
  for (final card in book.relations) {
    final bond = bondOf(book, card);
    if (bond != null && bond.has(one) && bond.has(two)) return bond;
  }
  return null;
}

/// Who is on stage with whom: how many played scenes two roles both speak in.
class SharedStage {
  SharedStage.of(StoryBook book) {
    final played = {for (final scene in book.scenes) scene.id};
    final inScene = <String, Set<String>>{};
    for (final block in book.source.blocks) {
      if (block.roles.isEmpty || !played.contains(block.sceneId)) continue;
      (inScene[block.sceneId] ??= {}).addAll(block.roles);
    }
    for (final MapEntry(key: scene, value: roles) in inScene.entries) {
      final refs = [
        for (final id in roles)
          if (book.figure(roleRef(id)) case final figure?) figure.ref,
      ];
      for (final a in refs) {
        for (final b in refs) {
          if (a != b) ((_scenes[a] ??= {})[b] ??= []).add(scene);
        }
      }
    }
  }

  final _scenes = <String, Map<String, List<String>>>{};

  /// The ids of the scenes both are in, in no order.
  List<String> scenes(String a, String b) => _scenes[a]?[b] ?? const [];

  /// Everybody [ref] is on stage with, the most frequent first.
  List<(String, int)> partnersOf(String ref) =>
      [
        for (final e in (_scenes[ref] ?? const {}).entries)
          (e.key, e.value.length),
      ]..sort((a, b) {
        final count = b.$2.compareTo(a.$2);
        return count != 0 ? count : a.$1.compareTo(b.$1);
      });
}

/// Where the characters stand in the net.
///
/// They stand on a fixed grid whose odd rows are shifted by half a step, so
/// no two are ever on top of each other. The relations are gone through in
/// the order they were made, and each one only seats those who have no place
/// yet: the same story always gives the same picture, and what is added last
/// leaves everybody else where they were. Those without a relation wait in
/// rows below.
class NetLayout {
  NetLayout._(this.spots, this.net, this.bounds);

  /// The middle of each character, by index.
  final List<Offset> spots;

  /// Around those who are connected, and around everybody; both with the
  /// space of a whole seat.
  final Rect net, bounds;

  /// [links] hold indexes below [count]. [seat] is the largest a name may
  /// get, [step] the way to the next one, of which only [pack] is used. [tall]
  /// is for a narrow screen.
  factory NetLayout.of({
    required int count,
    required List<(int, int)> links,
    required Size step,
    required Size seat,
    Offset pack = const Offset(1, 1),
    bool tall = false,
  }) {
    final seats = _Seating(count, step, seat, tall);
    for (final (a, b) in links) {
      if (a != b) seats.connect(a, b);
    }
    final spots = List<Offset?>.filled(count, null);
    var least = Offset.zero, most = Offset.zero, any = false;
    for (var i = 0; i < count; i++) {
      if (!seats.placed[i]) continue;
      final spot = spots[i] = Offset(
        seats.x[i] * pack.dx,
        seats.y[i] * pack.dy,
      );
      least = !any
          ? spot
          : Offset(math.min(least.dx, spot.dx), math.min(least.dy, spot.dy));
      most = !any
          ? spot
          : Offset(math.max(most.dx, spot.dx), math.max(most.dy, spot.dy));
      any = true;
    }
    final half = Offset(seat.width / 2, seat.height / 2);
    final net = Rect.fromPoints(least - half, most + half);
    // The others need less room between them: no line leads there.
    final loose = [
      for (var i = 0; i < count; i++)
        if (spots[i] == null) i,
    ];
    final wide = seat.width + 16, high = seat.height + 12;
    final perRow = math.max(
      tall ? 2 : 4,
      any ? ((net.width + 16) / wide).floor() : 0,
    );
    final top = any ? net.bottom + step.height * .6 + seat.height / 2 : 0.0;
    var bounds = net;
    for (final (at, i) in loose.indexed) {
      final spot = spots[i] = Offset(
        net.left + half.dx + (at % perRow) * wide,
        top + at ~/ perRow * high,
      );
      bounds = bounds.expandToInclude(
        Rect.fromPoints(spot - half, spot + half),
      );
    }
    return NetLayout._(List.unmodifiable(spots.cast<Offset>()), net, bounds);
  }
}

class _Seating {
  _Seating(int count, this.step, this.seat, this.tall)
    : placed = List.filled(count, false),
      _group = List.filled(count, -1),
      x = List.filled(count, 0),
      y = List.filled(count, 0),
      _col = List.filled(count, 0),
      _row = List.filled(count, 0),
      _near = List.generate(count, (_) => []);

  final Size step, seat;
  final bool tall;
  final List<bool> placed;
  final List<double> x, y;
  final List<int> _group, _col, _row;
  final List<List<int>> _near;
  final _links = <(int, int)>[];
  final _taken = <int, int>{};
  int _groups = 0;

  /// What a line costs that leads through a name, and one that crosses
  /// another. The way from one seat to the next costs about 1.
  static const _through = 5.0, _cross = 1.6, _crowd = .9;

  static int _key(int col, int row) => (row + 500) * 1000 + col + 500;
  double _xOf(int col, int row) => (col + (row.isOdd ? .5 : 0)) * step.width;

  void connect(int a, int b) {
    if (_near[a].contains(b)) return;
    if (!placed[a] && !placed[b]) {
      _seat(a, group: _groups++);
      _join(a, b);
      _seat(b, group: _group[a]);
      return;
    }
    if (!placed[a] || !placed[b]) {
      _join(a, b);
      final late = placed[a] ? b : a;
      _seat(late, group: _group[placed[a] ? a : b]);
      return;
    }
    _join(a, b);
    if (_group[a] != _group[b]) return _merge(a, b);
    _improve(a, b);
  }

  void _join(int a, int b) {
    _near[a].add(b);
    _near[b].add(a);
    _links.add((a, b));
  }

  void _seat(int i, {required int group}) {
    _group[i] = group;
    final (col, row, _) = _best(i);
    _put(i, col, row);
  }

  void _put(int i, int col, int row) {
    _col[i] = col;
    _row[i] = row;
    x[i] = _xOf(col, row);
    y[i] = row * step.height;
    placed[i] = true;
    _taken[_key(col, row)] = i;
  }

  void _lift(int i) {
    _taken.remove(_key(_col[i], _row[i]));
    placed[i] = false;
  }

  /// Two groups become one: the smaller comes over, the other stays.
  void _merge(int a, int b) {
    int size(int group) => _group.where((g) => g == group).length;
    final sizeA = size(_group[a]), sizeB = size(_group[b]);
    final stays = sizeA != sizeB
        ? (sizeA > sizeB ? a : b)
        : (_group[a] < _group[b] ? a : b);
    final comes = stays == a ? b : a;
    final old = _group[comes], group = _group[stays];
    final all = [
      for (var i = 0; i < _group.length; i++)
        if (_group[i] == old) i,
    ];
    all.forEach(_lift);
    final queue = [comes], seen = {comes};
    for (var i = 0; i < queue.length; i++) {
      _seat(queue[i], group: group);
      for (final next in _near[queue[i]]) {
        if (_group[next] == old && seen.add(next)) queue.add(next);
      }
    }
  }

  /// A line between two who both had their place: one of them may move, and
  /// whoever it would lead through, but only where that helps a lot.
  void _improve(int a, int b) {
    final moved = _shift(a, b);
    for (var i = 0; i < placed.length; i++) {
      if (i == a || i == b || !placed[i] || _near[i].length > 2) continue;
      if (_blocks(x[a], y[a], x[b], y[b], x[i], y[i])) _shift(i, null);
    }
    if (moved) _shift(a, b);
  }

  /// Moves [a] or [b], whichever gains more.
  bool _shift(int a, int? b) {
    ({int i, int col, int row, double gain})? best;
    for (final i in [a, ?b]) {
      _lift(i);
      final now = _cost(i, x[i], y[i], double.infinity);
      final (col, row, cost) = _best(i);
      _put(i, _col[i], _row[i]);
      final gain = now - cost;
      // Who knows many holds the picture together.
      if (gain > 1 + _near[i].length * .25 && gain > (best?.gain ?? 0)) {
        best = (i: i, col: col, row: row, gain: gain);
      }
    }
    if (best == null) return false;
    _lift(best.i);
    _put(best.i, best.col, best.row);
    return true;
  }

  /// The best free seat for [i], and what it costs.
  (int, int, double) _best(int i) {
    var cx = 0.0, cy = 0.0, n = 0;
    for (final other in _near[i]) {
      if (!placed[other]) continue;
      cx += x[other];
      cy += y[other];
      n++;
    }
    final row0 = n == 0 ? 0 : (cy / n / step.height).round();
    final col0 = n == 0 ? 0 : (cx / n / step.width).round();
    for (var reach = 4; ; reach += 4) {
      final seats = <(int, int, double)>[];
      for (var row = row0 - reach; row <= row0 + reach; row++) {
        for (var col = col0 - reach; col <= col0 + reach; col++) {
          if (_taken.containsKey(_key(col, row))) continue;
          seats.add((col, row, _way(i, _xOf(col, row), row * step.height)));
        }
      }
      if (seats.isEmpty) continue;
      // The nearest first: most of the others are out before their lines are
      // looked at.
      seats.sort((a, b) {
        final way = a.$3.compareTo(b.$3);
        if (way != 0) return way;
        return a.$2 != b.$2 ? a.$2.compareTo(b.$2) : a.$1.compareTo(b.$1);
      });
      var best = (seats.first.$1, seats.first.$2, double.infinity);
      for (final (col, row, way) in seats) {
        if (way >= best.$3) break;
        final cost = _cost(i, _xOf(col, row), row * step.height, best.$3);
        if (cost < best.$3) best = (col, row, cost);
      }
      return best;
    }
  }

  /// How far [i] is from those it knows there, and from the middle.
  double _way(int i, double px, double py) {
    final dx = px / step.width, dy = py / step.height;
    // A phone is higher than wide, any other screen the other way round.
    var cost = tall
        ? dx * dx * .22 + dy.abs() * .08
        : dx.abs() * .1 + dy * dy * .05;
    for (final other in _near[i]) {
      if (!placed[other]) continue;
      final ox = (px - x[other]) / step.width;
      final oy = (py - y[other]) / step.height;
      final way = math.sqrt(ox * ox + oy * oy * .45);
      cost += way * way * .9 + way * .4;
    }
    return cost;
  }

  /// The whole cost; may stop as soon as it is above [limit].
  double _cost(int i, double px, double py, double limit) {
    var cost = _way(i, px, py), alone = true;
    for (final other in _near[i]) {
      if (!placed[other]) continue;
      alone = false;
      for (var k = 0; k < placed.length; k++) {
        if (!placed[k] || k == other || k == i) continue;
        if (_blocks(px, py, x[other], y[other], x[k], y[k])) cost += _through;
      }
      if (cost >= limit) return cost;
      final mx = (px + x[other]) / 2, my = (py + y[other]) / 2;
      for (final (a, b) in _links) {
        if (a == i || b == i || !placed[a] || !placed[b]) continue;
        // The words of both would stand on each other.
        if ((mx - (x[a] + x[b]) / 2).abs() < seat.width * .7 &&
            (my - (y[a] + y[b]) / 2).abs() < 20) {
          cost += _crowd;
        }
        if (a == other || b == other) continue;
        if (_crosses(px, py, x[other], y[other], x[a], y[a], x[b], y[b])) {
          cost += _cross;
        }
      }
      if (cost >= limit) return cost;
    }
    for (final (a, b) in _links) {
      if (a == i || b == i || !placed[a] || !placed[b]) continue;
      if (_blocks(x[a], y[a], x[b], y[b], px, py)) cost += _through;
    }
    if (alone) {
      // The first of a new group leaves room for those who follow.
      for (var k = 0; k < placed.length; k++) {
        if (!placed[k]) continue;
        final dx = (px - x[k]).abs() / step.width;
        final dy = (py - y[k]).abs() / step.height;
        if (dx < 1.3 && dy < 1.6) cost += 2;
      }
    }
    return cost;
  }

  /// Whether the line leads through the seat at [px], [py].
  bool _blocks(
    double ax,
    double ay,
    double bx,
    double by,
    double px,
    double py,
  ) => lineMeets(ax - px, ay - py, bx - px, by - py, seat.width / 2 + 4, 24);

  static bool _crosses(
    double ax,
    double ay,
    double bx,
    double by,
    double cx,
    double cy,
    double dx,
    double dy,
  ) {
    double side(
      double px,
      double py,
      double qx,
      double qy,
      double rx,
      double ry,
    ) => (qx - px) * (ry - py) - (qy - py) * (rx - px);
    return side(ax, ay, bx, by, cx, cy) * side(ax, ay, bx, by, dx, dy) < 0 &&
        side(cx, cy, dx, dy, ax, ay) * side(cx, cy, dx, dy, bx, by) < 0;
  }
}

/// Whether the line from a to b meets the box around the origin that reaches
/// [w] to both sides and [h] up and down.
bool lineMeets(double ax, double ay, double bx, double by, double w, double h) {
  var from = 0.0, to = 1.0;
  final dx = bx - ax, dy = by - ay;
  for (final (start, way, half) in [(ax, dx, w), (ay, dy, h)]) {
    if (way == 0) {
      if (start.abs() > half) return false;
      continue;
    }
    final one = (-half - start) / way, two = (half - start) / way;
    from = math.max(from, math.min(one, two));
    to = math.min(to, math.max(one, two));
    if (from > to) return false;
  }
  return true;
}

/// A line of the net between two middles: straight, or a bow of [bend] to one
/// side where somebody stands in the way.
class NetLine {
  const NetLine(this.a, this.b, [this.bend = 0]);
  final Offset a, b;
  final double bend;

  /// What pulls the bow; twice as far out as the bow itself gets.
  Offset get pull {
    final way = b - a, length = way.distance;
    final middle = (a + b) / 2;
    if (bend == 0 || length == 0) return middle;
    return middle + Offset(-way.dy, way.dx) / length * bend * 2;
  }

  Offset at(double t) {
    final s = 1 - t;
    return a * (s * s) + pull * (2 * s * t) + b * (t * t);
  }

  /// Whether it leads through [box].
  bool meets(Rect box) {
    final middle = box.center, w = box.width / 2, h = box.height / 2;
    var from = a - middle;
    final steps = bend == 0 ? 1 : 12;
    for (var i = 1; i <= steps; i++) {
      final to = at(i / steps) - middle;
      if (lineMeets(from.dx, from.dy, to.dx, to.dy, w, h)) return true;
      from = to;
    }
    return false;
  }

  double distanceTo(Offset point) {
    var least = double.infinity, from = a;
    final steps = bend == 0 ? 1 : 12;
    for (var i = 1; i <= steps; i++) {
      final to = at(i / steps), way = to - from;
      final square = way.distanceSquared;
      final t = square == 0
          ? 0.0
          : (((point - from).dx * way.dx + (point - from).dy * way.dy) / square)
                .clamp(0.0, 1.0);
      least = math.min(least, (point - from - way * t).distance);
      from = to;
    }
    return least;
  }

  /// The straightest first.
  static const _bends = [
    0.0, 22.0, -22.0, 36.0, -36.0, 52.0, -52.0, 72.0, -72.0, //
    96.0, -96.0, 124.0, -124.0,
  ];

  /// The line from [a] to [b] that leads through as few of [boxes] as it can,
  /// as straight as possible: rather past the corner of a name than right
  /// through it. [least] keeps two between the same apart.
  static NetLine around(
    Offset a,
    Offset b,
    Iterable<Rect> boxes, {
    double least = 0,
  }) {
    var best = NetLine(a, b, least), fewest = 1 << 30;
    for (final bend in _bends) {
      final line = NetLine(a, b, bend + (bend < 0 ? -least : least));
      var cost = 0;
      for (final box in boxes) {
        if (!line.meets(box)) continue;
        cost += line.meets(box.deflate(box.shortestSide / 3)) ? 3 : 1;
      }
      if (cost < fewest) {
        best = line;
        fewest = cost;
      }
      if (cost == 0) break;
    }
    return best;
  }
}

/// Where the words on the lines go, each [sizes] large: on their line, on no
/// name, on no other words ([taken] are there already), and if possible on no
/// other line. Null where there is no such place.
List<Rect?> placeWords(
  List<NetLine> lines,
  List<Size?> sizes,
  List<Rect> names, {
  Iterable<Rect> taken = const [],
}) {
  final found = List<Rect?>.filled(lines.length, null);
  final words = [...taken];
  // The short lines have the least choice.
  final order = [
    for (var i = 0; i < lines.length; i++)
      if (sizes[i] != null) i,
  ];
  double length(int i) => (lines[i].b - lines[i].a).distanceSquared;
  order.sort((a, b) {
    final way = length(a).compareTo(length(b));
    return way != 0 ? way : a.compareTo(b);
  });
  for (final i in order) {
    final line = lines[i], size = sizes[i]!;
    Rect? spare;
    for (final t in const [.5, .43, .57, .36, .64, .29, .71]) {
      final box = Rect.fromCenter(
        center: line.at(t),
        width: size.width,
        height: size.height,
      );
      final air = box.inflate(3);
      if (names.any(air.overlaps) || words.any(air.overlaps)) continue;
      spare ??= box;
      var free = true;
      for (var k = 0; k < lines.length && free; k++) {
        free = k == i || !lines[k].meets(box);
      }
      if (!free) continue;
      spare = box;
      break;
    }
    if (spare == null) continue;
    found[i] = spare;
    words.add(spare);
  }
  return found;
}

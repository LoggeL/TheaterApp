import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';

/// Soft light, velvet folds and small shapes from coloured triangles, drawn
/// in a single call.
///
/// A gradient, a blurred shadow or a rounded clip is a kind of drawing of its
/// own, and on an iPhone every new kind compiles a shader while the picture
/// waits for it. Triangles that carry their colours at the corners are always
/// the same kind, whatever they show, and the runner uses it as well. Edges
/// that should be smooth fade out over the last pixel.
class StageMesh {
  Float32List _positions = Float32List(256);
  Int32List _colors = Int32List(128);
  Uint16List _indices = Uint16List(384);
  int _verts = 0, _count = 0;

  static final _paint = Paint();

  bool get isEmpty => _count == 0;

  int _vertex(double x, double y, int argb) {
    if (_verts == _colors.length) {
      _positions = Float32List(_verts * 4)..setAll(0, _positions);
      _colors = Int32List(_verts * 2)..setAll(0, _colors);
    }
    _positions[_verts * 2] = x;
    _positions[_verts * 2 + 1] = y;
    _colors[_verts] = argb;
    return _verts++;
  }

  void _triangle(int a, int b, int c) {
    if (_count + 3 > _indices.length) {
      _indices = Uint16List(_indices.length * 2)..setAll(0, _indices);
    }
    _indices[_count++] = a;
    _indices[_count++] = b;
    _indices[_count++] = c;
  }

  /// Four corners in order around the shape, each with its colour.
  void quad(
    Offset a,
    Color ca,
    Offset b,
    Color cb,
    Offset c,
    Color cc,
    Offset d,
    Color cd,
  ) {
    final v = _vertex(a.dx, a.dy, ca.toARGB32());
    _vertex(b.dx, b.dy, cb.toARGB32());
    _vertex(c.dx, c.dy, cc.toARGB32());
    _vertex(d.dx, d.dy, cd.toARGB32());
    _triangle(v, v + 1, v + 2);
    _triangle(v, v + 2, v + 3);
  }

  /// A rectangle, from [color] to [to] downwards or, if [across], sideways.
  void rect(Rect r, Color color, {Color? to, bool across = false}) {
    final end = to ?? color;
    quad(
      r.topLeft,
      color,
      r.topRight,
      across ? end : color,
      r.bottomRight,
      end,
      r.bottomLeft,
      across ? color : end,
    );
  }

  /// An oval out of rings: each of [rings] is a share of the radius with its
  /// colour, from the middle outwards.
  void oval(
    Offset center,
    double rx,
    double ry,
    List<(double, Color)> rings, {
    int sides = 36,
  }) {
    final middle = _vertex(center.dx, center.dy, rings.first.$2.toARGB32());
    var before = -1;
    for (final (share, color) in rings.skip(rings.first.$1 == 0 ? 1 : 0)) {
      final argb = color.toARGB32(), first = _verts;
      for (var i = 0; i < sides; i++) {
        final a = i * 2 * pi / sides;
        _vertex(
          center.dx + cos(a) * rx * share,
          center.dy + sin(a) * ry * share,
          argb,
        );
      }
      for (var i = 0; i < sides; i++) {
        final n = i + 1 == sides ? 0 : i + 1;
        if (before < 0) {
          _triangle(middle, first + i, first + n);
        } else {
          _triangle(before + i, first + i, first + n);
          _triangle(before + i, first + n, before + n);
        }
      }
      before = first;
    }
  }

  /// A filled disc with a smooth edge.
  void disc(Offset center, double r, Color color, {int sides = 28}) => oval(
    center,
    r + .5,
    r + .5,
    [(0, color), ((r - .5) / (r + .5), color), (1, color.withValues(alpha: 0))],
    sides: sides,
  );

  /// A line with smooth edges through [points].
  void line(List<Offset> points, double width, Color color) {
    final solid = color.toARGB32();
    final clear = color.withValues(alpha: 0).toARGB32();
    final core = max(0.0, width / 2 - .5), rim = core + 1;
    var before = -1;
    for (var i = 0; i < points.length; i++) {
      final from = points[max(0, i - 1)];
      final to = points[min(points.length - 1, i + 1)];
      final way = to - from, length = way.distance;
      if (length == 0) continue;
      final n = Offset(-way.dy, way.dx) / length, p = points[i];
      final first = _vertex(p.dx - n.dx * rim, p.dy - n.dy * rim, clear);
      _vertex(p.dx - n.dx * core, p.dy - n.dy * core, solid);
      _vertex(p.dx + n.dx * core, p.dy + n.dy * core, solid);
      _vertex(p.dx + n.dx * rim, p.dy + n.dy * rim, clear);
      if (before >= 0) {
        for (var k = 0; k < 3; k++) {
          _triangle(before + k, first + k, first + k + 1);
          _triangle(before + k, first + k + 1, before + k + 1);
        }
      }
      before = first;
    }
  }

  /// A gradient over [r]: a grid of [nx] by [ny] fields whose corners take
  /// their colour from [color], asked with shares from 0 to 1.
  void field(
    Rect r,
    int nx,
    int ny,
    Color Function(double across, double down) color,
  ) {
    final first = _verts;
    for (var y = 0; y <= ny; y++) {
      for (var x = 0; x <= nx; x++) {
        _vertex(
          r.left + r.width * x / nx,
          r.top + r.height * y / ny,
          color(x / nx, y / ny).toARGB32(),
        );
      }
    }
    for (var y = 0; y < ny; y++) {
      for (var x = 0; x < nx; x++) {
        final v = first + y * (nx + 1) + x;
        _triangle(v, v + 1, v + nx + 2);
        _triangle(v, v + nx + 2, v + nx + 1);
      }
    }
  }

  /// A band between two edges with as many points each.
  void band(List<Offset> one, Color c1, List<Offset> other, Color c2) {
    final a = c1.toARGB32(), b = c2.toARGB32(), first = _verts;
    for (var i = 0; i < one.length; i++) {
      _vertex(one[i].dx, one[i].dy, a);
      _vertex(other[i].dx, other[i].dy, b);
    }
    for (var i = 0; i + 1 < one.length; i++) {
      final v = first + i * 2;
      _triangle(v, v + 1, v + 3);
      _triangle(v, v + 3, v + 2);
    }
  }

  /// A shape whose corners are all in sight of [center], e.g. a star.
  void star(Offset center, List<Offset> corners, Color color, {Color? edge}) {
    final middle = _vertex(center.dx, center.dy, color.toARGB32());
    final argb = (edge ?? color).toARGB32(), first = _verts;
    for (final p in corners) {
      _vertex(p.dx, p.dy, argb);
    }
    for (var i = 0; i < corners.length; i++) {
      _triangle(
        middle,
        first + i,
        first + (i + 1 == corners.length ? 0 : i + 1),
      );
    }
  }

  /// The collected triangles, to be drawn more than once; the caller disposes
  /// of them.
  ui.Vertices build() => ui.Vertices.raw(
    ui.VertexMode.triangles,
    Float32List.sublistView(_positions, 0, _verts * 2),
    colors: Int32List.sublistView(_colors, 0, _verts),
    indices: Uint16List.sublistView(_indices, 0, _count),
  );

  /// Draws everything collected so far and starts anew.
  void draw(Canvas canvas) {
    if (isEmpty) return;
    final vertices = build();
    canvas.drawVertices(vertices, BlendMode.dst, _paint);
    vertices.dispose();
    _verts = 0;
    _count = 0;
  }
}

/// How far the edge of a round corner of [radius] lies inside at [at] from
/// the side: keeps folds inside a rounded card without clipping them.
double roundedInset(double at, double radius) {
  if (at >= radius) return 0;
  final d = radius - max(0.0, at);
  return radius - sqrt(max(0.0, radius * radius - d * d));
}

/// Velvet curtains at both sides and a valance above them, drawn into the
/// round corners of a stage of [size]. [inset] leaves its border free. A low
/// stage has no room for the [ties] that gather them.
void paintStageCurtain(
  StageMesh mesh,
  Size size, {
  required double radius,
  required double inset,
  required double drape,
  required double valance,
  double waist = .56,
  double swag = 1.5,
  int swags = 0,
  bool ties = true,
}) {
  const deep = Color(0xFF3E0E15);
  const mid = Color(0xFF6B1823);
  const bright = Color(0xFF8A202E);
  const gold = Color(0xFFE4AE39);
  final w = size.width, h = size.height, r = max(0.0, radius - inset);
  const rows = 14;
  // From the wall to the stage: folds as shares of the width with a colour.
  const folds = [
    (0.0, deep),
    (.2, mid),
    (.42, deep),
    (.68, bright),
    (.86, mid),
    (1.0, deep),
  ];
  for (final right in [false, true]) {
    Offset at(double x, double y) => Offset(right ? w - x : x, y);
    final edges = [for (final _ in folds) <Offset>[]];
    for (var i = 0; i <= rows; i++) {
      final t = i / rows, y = inset + (h - 2 * inset) * t;
      // Gathered at the waist, wider above than below it.
      final open = t < waist
          ? 1 - .44 * sin(t / waist * pi / 2)
          : .56 + .24 * (1 - cos((t - waist) / (1 - waist) * pi / 2));
      final wall = inset + roundedInset(min(y - inset, h - inset - y), r);
      final edge = max(wall, drape * open);
      for (var k = 0; k < folds.length; k++) {
        edges[k].add(at(wall + (edge - wall) * folds[k].$1, y));
      }
    }
    for (var k = 0; k + 1 < folds.length; k++) {
      mesh.band(edges[k], folds[k].$2, edges[k + 1], folds[k + 1].$2);
    }
    mesh.line(edges.last, 1.2, gold.withValues(alpha: .72));
    if (!ties) continue;
    final tie = inset + (h - 2 * inset) * waist;
    mesh.line(
      [at(inset + .5, tie), at(drape * .56, tie)],
      1.8,
      const Color(0xBFFFE7A3),
    );
  }
  final top = <Offset>[], bottom = <Offset>[];
  final columns = max(24, (w / 8).round());
  for (var i = 0; i <= columns; i++) {
    final x = inset + (w - 2 * inset) * i / columns;
    final y = inset + roundedInset(min(x - inset, w - inset - x), r);
    top.add(Offset(x, y));
    final hang = swags == 0 ? 0.0 : sin(i / columns * swags * pi).abs() * swag;
    bottom.add(Offset(x, max(y, valance - swag + hang)));
  }
  mesh.band(top, deep, bottom, mid);
  mesh.line(bottom, 1.5, gold);
}

/// The ground of a tile or a card: its border, optionally a coloured lip at
/// the bottom, and the sheet on top. Filled round shapes of one kind instead
/// of a clip, a border path and a shadow.
class StageGround extends CustomPainter {
  const StageGround({
    required this.color,
    required this.border,
    this.borderWidth = 1.5,
    this.radius = 14,
    this.lip = const [],
    this.lipHeight = 4,
  });

  final Color color, border;
  final double borderWidth, radius, lipHeight;

  /// Colours of the lip from left to right; empty for none.
  final List<Color> lip;

  static final _fill = Paint();

  @override
  void paint(Canvas canvas, Size size) {
    final b = borderWidth;
    void shape(double l, double t, double r, double bottom, Color c) =>
        canvas.drawRRect(
          RRect.fromLTRBR(
            l,
            t,
            r,
            bottom,
            Radius.circular(l > 0 ? radius - b : radius),
          ),
          _fill..color = c,
        );
    // Translucent borders would show the shapes below them.
    final edge = Color.alphaBlend(border, color);
    if (lip.isEmpty) {
      shape(0, 0, size.width, size.height, edge);
      shape(b, b, size.width - b, size.height - b, color);
      return;
    }
    for (var i = lip.length - 1; i >= 0; i--) {
      final right = size.width * (i + 1) / lip.length;
      shape(0, 0, right, size.height, lip[i]);
    }
    shape(0, 0, size.width, size.height - lipHeight, edge);
    shape(b, b, size.width - b, size.height - lipHeight, color);
  }

  @override
  bool shouldRepaint(StageGround old) =>
      old.color != color ||
      old.border != border ||
      old.borderWidth != borderWidth ||
      old.radius != radius ||
      old.lipHeight != lipHeight ||
      !listEquals(old.lip, lip);
}

/// A round progress bar out of two filled shapes, without a clip.
class StageBar extends StatelessWidget {
  const StageBar({
    super.key,
    required this.value,
    required this.color,
    required this.track,
    this.height = 6,
  });

  final double value, height;
  final Color color, track;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: height,
    width: double.infinity,
    child: CustomPaint(painter: _BarPainter(value, color, track)),
  );
}

class _BarPainter extends CustomPainter {
  const _BarPainter(this.value, this.color, this.track);
  final double value;
  final Color color, track;
  static final _fill = Paint();

  @override
  void paint(Canvas canvas, Size size) {
    final r = Radius.circular(size.height / 2);
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, r),
      _fill..color = track,
    );
    final share = value.clamp(0.0, 1.0);
    if (share == 0) return;
    canvas.drawRRect(
      RRect.fromLTRBR(
        0,
        0,
        max(size.height, size.width * share),
        size.height,
        r,
      ),
      _fill..color = color,
    );
  }

  @override
  bool shouldRepaint(_BarPainter old) =>
      old.value != value || old.color != color || old.track != track;
}

/// A round emblem with a rim and, if asked for, light around it.
class StageMedallion extends StatelessWidget {
  const StageMedallion({
    super.key,
    required this.size,
    required this.color,
    required this.rim,
    this.rimWidth = 1.6,
    this.light,
    this.glow,
    required this.child,
  });

  final double size, rimWidth;
  final Color color, rim;

  /// The lighter middle, if any.
  final Color? light;

  /// Light around the emblem; it reaches half its radius further out.
  final Color? glow;
  final Widget child;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: CustomPaint(
      painter: _MedallionPainter(color, rim, rimWidth, light ?? color, glow),
      child: Center(child: child),
    ),
  );
}

class _MedallionPainter extends CustomPainter {
  const _MedallionPainter(
    this.color,
    this.rim,
    this.rimWidth,
    this.light,
    this.glow,
  );
  final Color color, rim, light;
  final double rimWidth;
  final Color? glow;

  @override
  void paint(Canvas canvas, Size size) {
    final mesh = StageMesh();
    final c = size.center(Offset.zero), r = size.shortestSide / 2;
    final glow = this.glow;
    if (glow != null) {
      mesh.oval(c, r * 1.5, r * 1.5, [
        (0, glow),
        (.6, glow),
        (.78, glow.withValues(alpha: glow.a * .35)),
        (1, glow.withValues(alpha: 0)),
      ]);
    }
    final inner = r - rimWidth;
    mesh
      ..disc(c, r - .5, rim)
      ..oval(c, inner + .5, inner + .5, [
        (0, light),
        ((inner - .5) / (inner + .5), color),
        (1, color.withValues(alpha: 0)),
      ])
      ..draw(canvas);
  }

  @override
  bool shouldRepaint(_MedallionPainter old) =>
      old.color != color ||
      old.rim != rim ||
      old.rimWidth != rimWidth ||
      old.light != light ||
      old.glow != glow;
}

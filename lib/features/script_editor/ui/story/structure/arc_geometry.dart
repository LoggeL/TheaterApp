import 'dart:math' as math;

import 'structure_plan.dart';

/// Where everything of the arc stands. A scene is as wide as it is long, but
/// never too narrow to be hit.
class ArcGeometry {
  factory ArcGeometry({
    required StructurePlan plan,
    required double width,
    required double line,
    required double gap,
    required int lanes,
  }) {
    final scenes = plan.scenes, count = scenes.length;
    final total = plan.duration.inMilliseconds;
    final even = count == 0 ? width : width / count;
    final least = total == 0 ? even : math.min(44.0, even * .6);
    final edges = [0.0];
    for (final scene in scenes) {
      edges.add(
        edges.last +
            least +
            (total == 0
                ? 0
                : (width - least * count) *
                      scene.duration.inMilliseconds /
                      total),
      );
    }
    return ArcGeometry._(
      width: width,
      edges: edges,
      line: line,
      gap: gap,
      strip: plan.acts.isEmpty ? 0 : line + 14,
      lanes: lanes,
    );
  }

  ArcGeometry._({
    required this.width,
    required this.edges,
    required this.line,
    required this.gap,
    required this.strip,
    required this.lanes,
  });

  final double width;

  /// Where every scene begins, and the end of the last.
  final List<double> edges;

  /// The height of a line of small text.
  final double line;

  /// Between two levels.
  final double gap;

  /// The height of the names of the acts, 0 without acts.
  final double strip;

  /// Lines with steps below the arc.
  final int lanes;

  double get top => strip + 14;
  double get bottom => yOf(null);
  double get numbers => bottom + 12;
  double get laneTop => numbers + line + 8;
  double get laneHeight => line + 6;
  double get height =>
      lanes == 0 ? numbers + line + 4 : laneTop + laneHeight * lanes + 2;

  int get count => edges.length - 1;
  double centerOf(int scene) => (edges[scene] + edges[scene + 1]) / 2;
  double widthOf(int scene) => edges[scene + 1] - edges[scene];

  /// Whoever has no level stands apart, below „Ruhig“.
  double yOf(num? level) =>
      level == null ? top + 4 * gap + gap * 1.2 : top + (5 - level) * gap;

  /// The level next to a height; null is the line of those without one.
  int? levelAt(double y) {
    if (y > (yOf(1) + yOf(null)) / 2) return null;
    return (5 - (y - top) / gap).round().clamp(1, 5);
  }

  /// The scene at [x], also a little beside the arc.
  int sceneAt(double x) {
    var low = 0, high = count - 1;
    while (low < high) {
      final middle = (low + high + 1) >> 1;
      edges[middle] <= x ? low = middle : high = middle - 1;
    }
    return low;
  }

  /// The scene whose beginning is next to [x].
  int beginAt(double x) {
    final scene = sceneAt(x);
    return x > centerOf(scene) ? math.min(scene + 1, count - 1) : scene;
  }
}

/// How steep a soft line through these points is at each of them, so that it
/// never rises above the points it leads through.
List<double> slopesOf(List<double> xs, List<double> ys) {
  final count = xs.length;
  if (count < 2) return List.filled(count, 0);
  final steps = [
    for (var i = 1; i < count; i++)
      (ys[i] - ys[i - 1]) / math.max(xs[i] - xs[i - 1], .001),
  ];
  return [
    for (var i = 0; i < count; i++)
      if (i == 0)
        steps.first
      else if (i == count - 1)
        steps.last
      else if (steps[i - 1] * steps[i] <= 0)
        0
      else
        2 / (1 / steps[i - 1] + 1 / steps[i]),
  ];
}

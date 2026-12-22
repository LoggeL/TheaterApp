import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../../app/theme/stage_theme.dart';
import '../../domain/stage_runner.dart';
import 'runner_paints.dart';

IconData _pickupIcon(PickupKind kind) => switch (kind) {
  PickupKind.rose => Icons.local_florist,
  PickupKind.mask => Icons.theater_comedy,
  PickupKind.star => Icons.star_rounded,
};

Color _pickupColor(PickupKind kind) => switch (kind) {
  PickupKind.rose => RunnerColors.rose,
  PickupKind.mask => StageTheme.onInkAccent,
  PickupKind.star => RunnerColors.star,
};

/// Laid-out text by content and size, reused across frames until the stage
/// size changes. Popups, banners and the sandbag label share one frame, so
/// different sizes must not push each other out.
class RunnerGlyphs {
  /// On the web the labels name the bundled font. For a style without a
  /// family, CanvasKit takes every character from U+00A0 on (the "–" and
  /// "×" of the banners) as missing and searches the Noto fallback fonts;
  /// the first time it downloads one, and then lays out all text again.
  static const _font = kIsWeb ? 'Roboto' : null;

  double _stage = 0;
  final Map<Object, TextPainter> _cache = {};

  /// Called once per paint with the stage size; a new size drops the cache.
  void stage(double s) {
    if (s == _stage) return;
    _clear();
    _stage = s;
  }

  TextPainter icon(PickupKind kind, double size) {
    _bound();
    return _cache[(kind, size)] ??= _layout(
      String.fromCharCode(_pickupIcon(kind).codePoint),
      TextStyle(
        fontFamily: _pickupIcon(kind).fontFamily,
        package: _pickupIcon(kind).fontPackage,
        fontSize: size,
        color: _pickupColor(kind),
      ),
    );
  }

  TextPainter kg(double size) {
    _bound();
    return _cache[('kg', size)] ??= _layout(
      'kg',
      TextStyle(
        fontFamily: _font,
        color: const Color(0xFFF3E6CF),
        fontSize: size * .45,
        fontWeight: FontWeight.w800,
      ),
    );
  }

  /// A popup or banner line; [shadow] is the dark copy drawn behind it.
  TextPainter label(String text, double size, {bool shadow = false}) {
    _bound();
    return _cache[(text, size, shadow)] ??= _layout(
      text,
      TextStyle(
        fontFamily: _font,
        color: shadow ? const Color(0xE6000000) : const Color(0xFFFFE7A3),
        fontSize: size,
        fontWeight: FontWeight.w900,
        letterSpacing: -.3,
      ),
    );
  }

  /// The name beside a ghost: one of the best three in its medal's colour.
  TextPainter tag(String text, double size, int rank) {
    _bound();
    return _cache[('tag', text, size)] ??= _layout(
      text,
      TextStyle(
        fontFamily: _font,
        color: _ghostTagColors[rank >= 1 && rank <= 3 ? rank - 1 : 3],
        fontSize: size,
        fontWeight: FontWeight.w800,
      ),
    );
  }

  /// Short label above a highlighted ghost crash marker (top 3 or own run).
  TextPainter crashTag(String text, double size, int rank, bool me) {
    _bound();
    final color = rank >= 1 && rank <= 3
        ? _ghostTagColors[rank - 1]
        : me
        ? const Color(0xF0FF8A5C)
        : _ghostTagColors[3];
    return _cache[('crashTag', text, size, rank, me)] ??= _layout(
      text,
      TextStyle(
        fontFamily: _font,
        color: color,
        fontSize: size,
        fontWeight: FontWeight.w800,
      ),
    );
  }

  static const _ghostTagColors = [
    Color(0xE6F2C45A),
    Color(0xE6D5DCE2),
    Color(0xE6D9A06A),
    Color(0xE6E6EDF2),
  ];

  /// A safety net: sizes that keep changing must not grow the cache forever.
  void _bound() {
    if (_cache.length > 64) _clear();
  }

  void _clear() {
    for (final p in _cache.values) {
      p.dispose();
    }
    _cache.clear();
  }

  static TextPainter _layout(String text, TextStyle style) => TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: TextDirection.ltr,
  )..layout();
}

void paintCentered(Canvas canvas, TextPainter p, Offset center) =>
    p.paint(canvas, center - Offset(p.width / 2, p.height / 2));

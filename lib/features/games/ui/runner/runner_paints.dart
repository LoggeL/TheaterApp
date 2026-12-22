import 'package:flutter/material.dart';

/// The colours of the painted stage.
abstract final class RunnerColors {
  static const stageDark = Color(0xFF151A17);
  static const wall = Color(0xFF1D2420);
  static const velvet = Color(0xFF8E2420);
  static const velvetDark = Color(0xFF5E1714);
  static const gold = Color(0xFFD9A441);
  static const floor = Color(0xFF3B2A1E);
  static const plank = Color(0xFF2C1F16);
  static const floorEdge = Color(0xFF6B4A30);
  static const wood = Color(0xFFB07A45);
  static const woodDark = Color(0xFF7D532C);
  static const canvas = Color(0xFFD9CBB0);
  static const canvasEdge = Color(0xFF8E7D62);
  static const metal = Color(0xFF59605C);
  static const beam = Color(0xFFFFF1C9);
  static const sack = Color(0xFF8A6A48);
  static const rope = Color(0xFFBDB29C);
  static const rose = Color(0xFFE5486B);
  static const star = Color(0xFFFFC94A);
  static const crowd = Color(0xFF07090A);
  static const house = Color(0xFF231412);

  /// The same as raw ARGB, for vertices.
  static const velvetArgb = 0xFF8E2420, velvetDarkArgb = 0xFF5E1714;
}

/// Paints the stage and its decoration share.
abstract final class RunnerPaints {
  static final velvet = fillPaint(RunnerColors.velvet);
  static final velvetFold = fillPaint(RunnerColors.velvetDark);
  static final gold = fillPaint(RunnerColors.gold);
  static final floor = fillPaint(RunnerColors.floor);
  static final floorEdge = strokePaint(RunnerColors.floorEdge, 2);
}

Paint fillPaint(Color color) => Paint()..color = color;
Paint strokePaint(Color color, double width) => Paint()
  ..color = color
  ..strokeWidth = width
  ..style = PaintingStyle.stroke;

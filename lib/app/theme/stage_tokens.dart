import 'package:flutter/material.dart';

import '../../shared/layout/breakpoints.dart';

/// Distances. Everything between and inside blocks uses one of these.
abstract final class StageSpace {
  static const double xs = 4;
  static const double s = 8;
  static const double m = 12;
  static const double l = 16;
  static const double xl = 24;
  static const double xxl = 32;

  /// Side margin of a page: 16 on phones, 24 from [Breakpoints.compact] on.
  static double page(BuildContext context) =>
      pageForWidth(MediaQuery.sizeOf(context).width);

  static double pageForWidth(double width) =>
      width >= Breakpoints.compact ? xl : l;
}

/// Corner radii, one per kind of surface.
abstract final class StageRadius {
  /// Buttons, chips, input fields, date and icon blocks.
  static const double control = 12;

  /// Sheets of rows and cards.
  static const double sheet = 16;

  /// The one dark card of a page.
  static const double spotlight = 24;

  /// Bottom sheets.
  static const double bottomSheet = 28;

  static const controlAll = BorderRadius.all(Radius.circular(control));
  static const sheetAll = BorderRadius.all(Radius.circular(sheet));
  static const spotlightAll = BorderRadius.all(Radius.circular(spotlight));
}

/// Type roles without a colour: text takes the one of its surroundings,
/// quiet lines use `colorScheme.onSurfaceVariant`.
abstract final class StageText {
  /// Title of a main section ("Termine.").
  static const page = TextStyle(
    fontSize: 28,
    height: 1.15,
    letterSpacing: -.8,
    fontWeight: FontWeight.w900,
  );

  /// Title of a detail page.
  static const detail = TextStyle(
    fontSize: 24,
    height: 1.2,
    letterSpacing: -.5,
    fontWeight: FontWeight.w900,
  );

  /// Title on the dark card.
  static const spotlight = TextStyle(
    fontSize: 22,
    height: 1.2,
    letterSpacing: -.4,
    fontWeight: FontWeight.w900,
  );

  static const section = TextStyle(
    fontSize: 17,
    height: 1.25,
    letterSpacing: -.2,
    fontWeight: FontWeight.w900,
  );

  /// A row that is an event or asks for something.
  static const rowStrong = TextStyle(
    fontSize: 16,
    height: 1.25,
    letterSpacing: 0,
    fontWeight: FontWeight.w700,
  );

  /// Any other row.
  static const row = TextStyle(
    fontSize: 16,
    height: 1.25,
    letterSpacing: 0,
    fontWeight: FontWeight.w500,
  );

  /// The second line of a row.
  static const note = TextStyle(
    fontSize: 13,
    height: 1.35,
    letterSpacing: 0,
    fontWeight: FontWeight.w400,
  );

  static const button = TextStyle(
    fontSize: 15,
    height: 1.25,
    letterSpacing: 0,
    fontWeight: FontWeight.w700,
  );

  /// Chips, small buttons and answers.
  static const chip = TextStyle(
    fontSize: 13,
    height: 1.25,
    letterSpacing: 0,
    fontWeight: FontWeight.w700,
  );

  /// The smallest text in the app.
  static const small = TextStyle(
    fontSize: 12,
    height: 1.25,
    letterSpacing: 0,
    fontWeight: FontWeight.w700,
  );

  /// From a text scale of 1.3 on, controls that share a line move below
  /// each other.
  static bool isLarge(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(10) >= 13;
}

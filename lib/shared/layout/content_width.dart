import 'package:flutter/material.dart';

import '../../app/theme/stage_tokens.dart';
import 'breakpoints.dart';

/// Centers readable content while retaining the full route and its background.
class ContentWidth extends StatelessWidget {
  const ContentWidth({super.key, required this.child, this.maxWidth = 840});
  final Widget child;
  final double maxWidth;
  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: child,
    ),
  );
}

/// How much of the window the section rail takes from the page beside it.
/// The shell and the frame around opened pages set it.
class RailInset extends InheritedWidget {
  const RailInset({super.key, required this.width, required super.child});
  final double width;

  static double of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<RailInset>()?.width ?? 0;

  @override
  bool updateShouldNotify(RailInset oldWidget) => oldWidget.width != width;
}

/// The width of the page, beside the rail where there is one.
double pageWidth(BuildContext context) =>
    MediaQuery.sizeOf(context).width - RailInset.of(context);

/// Centers a column on the page: at most [maxWidth] wide with its margins,
/// or as wide as every other page to read or fill in.
EdgeInsets pagePadding(
  BuildContext context, {
  double maxWidth = Breakpoints.readablePage,
  double top = 24,
  double bottom = 32,
}) {
  final margin = StageSpace.page(context);
  final width = pageWidth(context);
  final side = width > maxWidth ? (width - maxWidth) / 2 + margin : margin;
  return EdgeInsets.fromLTRB(side, top, side, bottom);
}

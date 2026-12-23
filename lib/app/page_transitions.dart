import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import '../shared/layout/breakpoints.dart';

/// How pages come and go: a short slide on phones, at once in wide windows,
/// where the rail stays in place. Only one layer moves; nothing fades, so no
/// page has to be drawn into a picture of its own first.
///
/// iOS keeps its own transition with the swipe from the edge.
const stagePageTransitions = PageTransitionsTheme(
  builders: {
    TargetPlatform.android: StagePageTransitionsBuilder(),
    TargetPlatform.iOS: kIsWeb
        ? StagePageTransitionsBuilder()
        : CupertinoPageTransitionsBuilder(),
    TargetPlatform.macOS: StagePageTransitionsBuilder(),
    TargetPlatform.windows: StagePageTransitionsBuilder(),
    TargetPlatform.linux: StagePageTransitionsBuilder(),
  },
);

final _themes = Expando<ThemeData>('stagePageTransitions');

/// [theme] with the [stagePageTransitions]; the same one every time, as the
/// whole app depends on it.
ThemeData withStagePageTransitions(ThemeData theme) => _themes[theme] ??= theme
    .copyWith(pageTransitionsTheme: stagePageTransitions);

class StagePageTransitionsBuilder extends PageTransitionsBuilder {
  const StagePageTransitionsBuilder();

  static final _slide = Tween<Offset>(
    begin: const Offset(1, 0),
    end: Offset.zero,
  ).chain(CurveTween(curve: Curves.easeOutCubic));

  @override
  Duration get transitionDuration => const Duration(milliseconds: 200);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 150);

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final wide = MediaQuery.sizeOf(context).width >= Breakpoints.rail;
    // The same widgets around the page from its first to its last frame:
    // leaving one out in between would move the page within the tree and
    // build all of it anew.
    return SlideTransition(
      position: wide
          ? const AlwaysStoppedAnimation(Offset.zero)
          : animation.drive(_slide),
      child: Offstage(
        offstage: wide && animation.status == AnimationStatus.reverse,
        child: child,
      ),
    );
  }
}

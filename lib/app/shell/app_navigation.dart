import 'dart:ui' show SemanticsRole;

import 'package:flutter/material.dart';

import '../../core/app_controller.dart';
import '../../features/games/games.dart';
import '../../shared/feedback.dart';
import '../../shared/layout/breakpoints.dart';
import '../../shared/layout/content_width.dart';
import '../brand.dart';
import '../theme/stage_theme.dart';
import '../theme/stage_tokens.dart';
import 'app_destinations.dart';
import 'app_section.dart';

export 'app_destinations.dart' show AppDestination, appNavigationDestinations;

/// Keeps section selection available to routes opened above the app shell.
/// [controller] lets pages opened with `openPage` show the section rail.
class AppNavigationScope extends InheritedNotifier<ValueNotifier<int>> {
  const AppNavigationScope({
    super.key,
    required ValueNotifier<int> selection,
    this.controller,
    required super.child,
  }) : super(notifier: selection);
  final AppController? controller;

  static ValueNotifier<int>? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<AppNavigationScope>()
      ?.notifier;

  /// The selected section without listening to it: whoever shows it listens
  /// to the notifier in the one widget that changes.
  static ValueNotifier<int>? selectionOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<AppNavigationScope>()?.notifier;

  /// The signed-in session's controller, without listening to it.
  static AppController? controllerOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<AppNavigationScope>()?.controller;

  @override
  bool updateShouldNotify(AppNavigationScope oldWidget) =>
      super.updateShouldNotify(oldWidget) || oldWidget.controller != controller;
}

/// An icon with the badge of [count] things that wait.
class CountedIcon extends StatelessWidget {
  const CountedIcon(this.icon, this.count, {super.key, this.color});
  final IconData icon;
  final int count;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final icon = Icon(this.icon, color: color);
    return count == 0
        ? icon
        : Badge(
            // Like the icon it sits on, the badge hardly grows.
            label: Text(
              count > 99 ? '99+' : '$count',
              textScaler: MediaQuery.textScalerOf(
                context,
              ).clamp(maxScaleFactor: 1.3),
            ),
            child: icon,
          );
  }
}

/// The phone navigation bar: flat, without ripple or animation. Choosing a
/// section builds only the two entries that change.
class AppNavigationBar extends StatefulWidget {
  const AppNavigationBar({
    super.key,
    required this.destinations,
    required this.selectedIndex,
    required this.onDestinationSelected,
  });
  final List<AppDestination> destinations;
  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;

  @override
  State<AppNavigationBar> createState() => _AppNavigationBarState();
}

class _AppNavigationBarState extends State<AppNavigationBar> {
  List<AppNavigationBarItem> _items = const [];

  void _select(int index) => widget.onDestinationSelected(index);

  /// The entry shown so far where nothing about it has changed, so that
  /// Flutter skips it.
  AppNavigationBarItem _item(int index) {
    final item = AppNavigationBarItem._(
      destination: widget.destinations[index],
      selected: index == widget.selectedIndex,
      index: index,
      total: widget.destinations.length,
      onSelected: _select,
    );
    return index < _items.length && _items[index]._sameAs(item)
        ? _items[index]
        : item;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // The view padding stays while the keyboard covers the bar.
    final inset = MediaQuery.viewPaddingOf(context);
    _items = [for (var i = 0; i < widget.destinations.length; i++) _item(i)];
    return Material(
      color: theme.navigationBarTheme.backgroundColor,
      shape: Border(
        top: BorderSide(
          color: theme.colorScheme.outlineVariant.withValues(alpha: .6),
        ),
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(inset.left, 0, inset.right, inset.bottom),
        child: Semantics(
          role: SemanticsRole.tabBar,
          explicitChildNodes: true,
          container: true,
          child: Row(
            children: [for (final item in _items) Expanded(child: item)],
          ),
        ),
      ),
    );
  }
}

/// One entry of the [AppNavigationBar].
class AppNavigationBarItem extends StatelessWidget {
  const AppNavigationBarItem._({
    required this.destination,
    required this.selected,
    required this.index,
    required this.total,
    required this.onSelected,
  });
  final AppDestination destination;
  final bool selected;
  final int index, total;
  final ValueChanged<int> onSelected;

  static const double height = 64;

  /// How wide the longest label ("Drehbuch") is at 12 points.
  static const double _longestLabel = 54;

  bool _sameAs(AppNavigationBarItem other) =>
      destination == other.destination &&
      selected == other.selected &&
      index == other.index &&
      total == other.total &&
      onSelected == other.onSelected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), scheme = theme.colorScheme;
    final color = selected ? scheme.onSurface : scheme.onSurfaceVariant;
    final count = destination.count, status = destination.status;
    // Labels grow with the text size as far as the longest still fits on
    // one line, at most by the 1.3 of Material's own bar.
    final slot = MediaQuery.sizeOf(context).width / total;
    final entry = InkWell(
      onTap: () => onSelected(index),
      splashFactory: NoSplash.splashFactory,
      highlightColor: Colors.transparent,
      borderRadius: StageRadius.controlAll,
      child: ExcludeSemantics(
        child: SizedBox(
          height: height,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  color: selected
                      ? StageTheme.selectedTint(theme.brightness)
                      : null,
                  borderRadius: StageRadius.controlAll,
                ),
                child: SizedBox(
                  width: 56,
                  height: 32,
                  child: Center(
                    child: CountedIcon(
                      selected ? destination.selectedIcon : destination.icon,
                      count,
                      color: color,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 2),
              Text(
                destination.label,
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.ellipsis,
                textScaler: MediaQuery.textScalerOf(
                  context,
                ).clamp(maxScaleFactor: (slot / _longestLabel).clamp(1, 1.3)),
                style: StageText.small.copyWith(
                  color: color,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    return MergeSemantics(
      child: Semantics(
        role: SemanticsRole.tab,
        selected: selected,
        label: [
          destination.label,
          if (count > 0) status,
          MaterialLocalizations.of(
            context,
          ).tabLabel(tabIndex: index + 1, tabCount: total),
        ].join('\n'),
        // A long press names what the badge counts.
        child: count == 0
            ? entry
            : Tooltip(
                message: status,
                excludeFromSemantics: true,
                child: entry,
              ),
      ),
    );
  }
}

/// The admin entry in the head of a phone's pages, with the registration
/// badge.
class AdminShortcutButton extends StatelessWidget {
  const AdminShortcutButton({
    super.key,
    required this.controller,
    required this.onPressed,
  });
  final AppController controller;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final registrations = controller.openRegistrationCount;
    return IconButton(
      tooltip: 'Admin',
      onPressed: onPressed,
      icon: Semantics(
        label: registrations == 0 ? null : registrationsLabel(registrations),
        child: ExcludeSemantics(
          child: CountedIcon(
            Icons.admin_panel_settings_outlined,
            registrations,
          ),
        ),
      ),
    );
  }
}

/// The rail's place of the game entry ([gameEntryShown]): after "Ich",
/// before "Admin". The sections keep their [AppSection] index; only the
/// rail counts the entry in between.
int get _gameSlot => AppSection.me.index + 1;

/// The section rail, with the app's logo on top. With the game entry the rail has one destination more
/// than there are sections: [selectedIndex] and [onSelected] still speak of
/// sections, the entry itself opens the game ([onGame], by default
/// [openStageRunner]). [gameOpen] marks the entry while the game or a page
/// it opened is shown; without [onGame] a tap on it then does nothing.
class AppNavigationRail extends StatelessWidget {
  const AppNavigationRail({
    super.key,
    required this.controller,
    required this.selectedIndex,
    required this.onSelected,
    this.onGame,
    this.gameOpen = false,
  });
  final AppController controller;
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final VoidCallback? onGame;
  final bool gameOpen;

  /// The rail has no tooltips of its own; screen readers get [status]
  /// (what the badge counts) with the label.
  static NavigationRailDestination _entry(AppDestination destination) {
    Widget icon(IconData data) => switch (destination) {
      AppDestination(count: 0) => Icon(data),
      AppDestination(:final count, :final status) => Tooltip(
        message: status,
        excludeFromSemantics: true,
        child: Semantics(
          label: status,
          child: ExcludeSemantics(child: CountedIcon(data, count)),
        ),
      ),
    };
    return NavigationRailDestination(
      icon: icon(destination.icon),
      selectedIcon: icon(destination.selectedIcon),
      label: Text(
        destination.label,
        maxLines: 1,
        softWrap: false,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }

  static const double _extendedWidth = 220;

  static bool _extended(BuildContext context) =>
      MediaQuery.sizeOf(context).width >= Breakpoints.extendedRail;

  /// What the rail takes from the window, with the line beside it.
  static double widthOf(BuildContext context) =>
      (_extended(context) ? _extendedWidth : 80) + 1;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), scheme = theme.colorScheme;
    final extended = _extended(context);
    final sections = appNavigationDestinations(controller);
    final game = gameEntryShown(controller);
    final slot = _gameSlot;
    final destinations = [
      ...sections.take(slot),
      if (game)
        const AppDestination(
          gameEntryLabel,
          gameEntryIcon,
          gameEntrySelectedIcon,
        ),
      ...sections.skip(slot),
    ];
    final section = selectedIndex.clamp(0, sections.length - 1);
    return NavigationRail(
      minExtendedWidth: _extendedWidth,
      extended: extended,
      // Low windows (a phone on its side) scroll the entries.
      scrollable: true,
      labelType: extended
          ? NavigationRailLabelType.none
          : NavigationRailLabelType.all,
      indicatorColor: StageTheme.selectedTint(theme.brightness),
      indicatorShape: const RoundedRectangleBorder(
        borderRadius: StageRadius.controlAll,
      ),
      selectedIconTheme: IconThemeData(color: scheme.onSurface),
      unselectedIconTheme: IconThemeData(color: scheme.onSurfaceVariant),
      // The rail uses these as they are: only the theme's names the font.
      selectedLabelTextStyle: theme.textTheme.labelLarge?.merge(
        StageText.chip.copyWith(color: scheme.onSurface),
      ),
      unselectedLabelTextStyle: theme.textTheme.labelLarge?.merge(
        StageText.chip.copyWith(
          color: scheme.onSurfaceVariant,
          fontWeight: FontWeight.w500,
        ),
      ),
      selectedIndex: game && gameOpen
          ? slot
          : game && section >= slot
          ? section + 1
          : section,
      onDestinationSelected: (index) {
        if (!game || index < slot) return onSelected(index);
        if (index > slot) return onSelected(index - 1);
        if (onGame != null) return onGame!();
        if (gameOpen) return;
        openStageRunner(context, controller);
      },
      // The narrow rail has room for the logo only.
      leading: Padding(
        padding: const EdgeInsets.fromLTRB(
          StageSpace.l,
          StageSpace.l,
          StageSpace.l,
          StageSpace.xl,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            HeaderLogo(controller: controller),
            if (extended) ...[
              const SizedBox(width: 10),
              Text(Brand.name, style: theme.textTheme.titleMedium),
            ],
          ],
        ),
      ),
      destinations: [
        for (final destination in destinations) _entry(destination),
      ],
    );
  }
}

/// Marks the outermost [DesktopRouteFrame] of a route, so that frames nested
/// inside it (a page that brings its own frame and was opened with
/// `openPage`) render only their child.
class _RouteFrameScope extends InheritedWidget {
  const _RouteFrameScope({required this.frame, required super.child});
  final _DesktopRouteFrameState frame;

  @override
  bool updateShouldNotify(_RouteFrameScope oldWidget) => false;
}

/// Preserves the app's section navigation on a wide screen. Idempotent: only
/// the outermost frame of a route shows the rail. A nested frame with
/// [enabled] false (e.g. the reader's stage mode) hides it. [pageType] is
/// the type of the route's screen: the game's page, and every page above it
/// (the Garderobe, the Wochenprobe, a figure), marks the rail's game entry
/// instead of the section it was opened from.
class DesktopRouteFrame extends StatefulWidget {
  const DesktopRouteFrame({
    super.key,
    required this.controller,
    this.selectedIndex,
    required this.child,
    this.enabled = true,
    this.pageType,
  });
  final AppController controller;

  /// The section the rail marks; the selected one when not set.
  final int? selectedIndex;
  final Widget child;
  final bool enabled;
  final Type? pageType;

  @override
  State<DesktopRouteFrame> createState() => _DesktopRouteFrameState();
}

class _DesktopRouteFrameState extends State<DesktopRouteFrame> {
  /// Nested frames that currently ask to hide the rail.
  final _hiddenBy = <Object>{};
  _DesktopRouteFrameState? _outer;

  /// The open routes of the game's page ([StageRunnerScreen]): a page above
  /// one of them belongs to the game, and the rail's game entry leads back
  /// to it there instead of starting the game anew.
  static final _gameRoutes = <Route<dynamic>>{};

  /// This frame's route while it is the game's page.
  Route<dynamic>? _gameRoute;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _trackGame();
  }

  @override
  void didUpdateWidget(DesktopRouteFrame oldWidget) {
    super.didUpdateWidget(oldWidget);
    _trackGame();
  }

  void _trackGame() {
    final route = isGamePage(widget.pageType) ? ModalRoute.of(context) : null;
    if (identical(route, _gameRoute)) return;
    if (_gameRoute case final old?) _gameRoutes.remove(old);
    _gameRoute = route;
    if (route != null) _gameRoutes.add(route);
  }

  /// Whether this frame's route is the game's page or above one: frames
  /// rebuild when their route's place changes ([ModalRoute.of]), so one
  /// below the game shows no mark once it is the top again.
  bool _inGame(NavigatorState? navigator) =>
      _gameRoute != null ||
      _gameRoutes.any(
        (route) => route.navigator == navigator && route.isActive,
      );

  void _hide(Object frame, bool hide) {
    final changed = hide ? _hiddenBy.add(frame) : _hiddenBy.remove(frame);
    // Called while descendants build: apply on the next frame.
    if (changed) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
    }
  }

  @override
  void dispose() {
    _outer?._hide(this, false);
    if (_gameRoute case final route?) _gameRoutes.remove(route);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _outer = context.getInheritedWidgetOfExactType<_RouteFrameScope>()?.frame;
    if (_outer != null) {
      _outer!._hide(this, !widget.enabled);
      return widget.child;
    }
    final wide = MediaQuery.sizeOf(context).width >= Breakpoints.rail;
    final selection = wide ? AppNavigationScope.maybeOf(context) : null;
    final rail =
        wide &&
        widget.enabled &&
        _hiddenBy.isEmpty &&
        selection != null &&
        widget.controller.hasAccess &&
        MediaQuery.textScalerOf(context).scale(14) <= 21;
    // Only depend on the route when the rail is actually shown (wide screens).
    if (rail) ModalRoute.of(context);
    final navigator = rail ? Navigator.maybeOf(context) : null;
    final inGame = rail && _inGame(navigator);
    // The page keeps its place in the tree when the rail comes or goes, so
    // its state survives resizing and the reader's stage mode.
    return Material(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (rail) ...[
            AppNavigationRail(
              key: const ValueKey('desktop-route-frame'),
              controller: widget.controller,
              selectedIndex: widget.selectedIndex ?? selection.value,
              gameOpen: inGame,
              onSelected: (index) async {
                // Unsaved input asks first; staying keeps the section.
                if (await popToFirst(context, Navigator.of(context))) {
                  selection.value = index;
                }
              },
              onGame: () async {
                // The game's own page stays as it is.
                if (_gameRoute != null) return;
                final navigator = Navigator.of(context);
                // A page the game opened: back to the game, its run kept.
                if (_inGame(navigator)) {
                  await popBackTo(context, navigator, _gameRoutes.contains);
                  return;
                }
                // Like a section: back to the start first, then the game.
                if (await popToFirst(context, navigator)) {
                  if (navigator.mounted) {
                    openStageRunner(navigator.context, widget.controller);
                  }
                }
              },
            ),
            const VerticalDivider(width: 1),
          ],
          Expanded(
            key: const ValueKey('route-frame-page'),
            // The tab key goes through the page before it reaches the rail,
            // which stands level with it.
            child: FocusTraversalGroup(
              child: _RouteFrameScope(
                frame: this,
                child: RailInset(
                  width: rail ? AppNavigationRail.widthOf(context) : 0,
                  child: widget.child,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

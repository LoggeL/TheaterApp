import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/app_controller.dart';
import '../../core/device_services.dart';
import '../../features/admin/ui/management_screen.dart';
import '../../features/events/ui/schedule_screen.dart';
import '../../features/games/games.dart';
import '../../features/games/ui/weekly_result_popup.dart';
import '../../features/me/ui/my_area_screen.dart';
import '../../features/messages/ui/communication_screen.dart';
import '../../features/messages/ui/post_filter.dart';
import '../../features/scripts/ui/productions_screen.dart';
import '../../features/today/ui/today_screen.dart';
import '../../shared/layout/breakpoints.dart';
import '../../shared/layout/content_width.dart';
import '../../shared/navigation.dart';
import '../../shared/widgets/page_header.dart';
import '../../shared/widgets/visible_listenable_builder.dart';
import '../brand.dart';
import '../platform/push_prompt.dart';
import '../theme/stage_tokens.dart';
import 'app_navigation.dart';
import 'app_section.dart';
import 'section_stack.dart';
import 'server_notices.dart';
import 'status_banners.dart';

class AppShell extends StatefulWidget {
  const AppShell({
    super.key,
    required this.controller,
    required this.devices,
    this.promptForPush = true,
    this.beforePushPrompt,
  });
  final AppController controller;
  final DeviceServices devices;
  final bool promptForPush;

  /// The push prompt waits for this, so startup dialogs never stack.
  final Future<void> Function()? beforePushPrompt;
  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  /// The section where no [AppNavigationScope] holds it.
  final _ownSelection = ValueNotifier(0);
  final _startupDialogs = Completer<void>();

  /// Something within the sections has the focus. Only then the keyboard is
  /// theirs and they make room for it: below a sheet with a field they stay
  /// as they are.
  bool _focused = false;

  ValueNotifier<int> get _selection =>
      AppNavigationScope.selectionOf(context) ?? _ownSelection;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        await widget.beforePushPrompt?.call();
        if (mounted && widget.promptForPush) {
          await requestPushOnOpen(context, widget.controller, widget.devices);
        }
      } finally {
        if (!_startupDialogs.isCompleted) _startupDialogs.complete();
      }
    });
  }

  @override
  void dispose() {
    _ownSelection.dispose();
    super.dispose();
  }

  void _openAdmin() =>
      openPage(context, AdminSectionPage(controller: widget.controller));

  void _select(int index) {
    final selection = _selection;
    if (index == selection.value) {
      // The active section again: back to its start.
      Navigator.of(context).popUntil((route) => route.isFirst);
    }
    selection.value = index;
  }

  void _open(AppSection section) => _select(section.index);

  /// Opens Post with everything in it, or with one kind.
  void _openPost([PostFilter filter = PostFilter.all]) {
    postFilterOf(widget.controller).value = filter;
    _open(AppSection.messages);
  }

  /// The sections in [AppSection] order.
  late final List<WidgetBuilder> _sections = [
    (_) => ContentWidth(
      maxWidth: 1360,
      child: TodayScreen(
        controller: widget.controller,
        onPlan: () => _open(AppSection.schedule),
        onScripts: () => _open(AppSection.scripts),
        onMessages: _openPost,
        onPolls: () => _openPost(PostFilter.polls),
      ),
    ),
    (_) => ContentWidth(
      maxWidth: 1360,
      child: ScheduleScreen(controller: widget.controller),
    ),
    (_) => ContentWidth(
      maxWidth: 1050,
      child: ProductionsScreen(controller: widget.controller),
    ),
    (_) => CommunicationScreen(controller: widget.controller),
    (_) => ContentWidth(
      maxWidth: 1100,
      child: MyAreaScreen(
        controller: widget.controller,
        devices: widget.devices,
      ),
    ),
    (_) => ManagementScreen(controller: widget.controller, embedded: true),
  ];

  // Below this only the parts that show something of the controller or of
  // the selected section listen to it: the scaffold itself stays as it is.
  // Covered by a page, all of them wait and catch up once they show again.
  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final wide = MediaQuery.sizeOf(context).width >= Breakpoints.rail;
    return WeeklyResultHost(
      controller: c,
      beforeCheck: () => _startupDialogs.future,
      child: ServerNoticeHost(
        controller: c,
        beforeCheck: () => _startupDialogs.future,
        child: QuietMediaQuery(
          child: Scaffold(
            resizeToAvoidBottomInset: _focused,
            body: Row(
              children: [
                if (wide) ...[
                  _ShellBuilder(
                    controller: c,
                    selection: _selection,
                    builder: (context, selected) => AppNavigationRail(
                      controller: c,
                      selectedIndex: selected,
                      onSelected: _select,
                    ),
                  ),
                  const VerticalDivider(width: 1),
                ],
                Expanded(
                  key: const ValueKey('shell-sections'),
                  child: Stack(
                    children: [
                      Positioned.fill(
                        child: _ShellHead(
                          controller: c,
                          wide: wide,
                          onAdmin: _openAdmin,
                          child: QuietMediaQuery(
                            // The bar below covers the inset, the scaffold
                            // makes room for the keyboard.
                            removeBottom: true,
                            // Level with the logo on the rail.
                            addTop: wide ? StageSpace.m : 0,
                            child: Focus(
                              canRequestFocus: false,
                              skipTraversal: true,
                              onFocusChange: (focused) =>
                                  setState(() => _focused = focused),
                              child: _ShellSections(
                                controller: c,
                                selection: _selection,
                                wide: wide,
                                sections: _sections,
                              ),
                            ),
                          ),
                        ),
                      ),
                      _BusyLine(controller: c),
                    ],
                  ),
                ),
              ],
            ),
            bottomNavigationBar: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ShellNotice(controller: c),
                if (wide)
                  const _BottomInset()
                else
                  _ShellBuilder(
                    controller: c,
                    selection: _selection,
                    builder: (context, selected) {
                      final destinations = appNavigationDestinations(
                        c,
                        includeAdmin: false,
                      );
                      return AppNavigationBar(
                        // Phones have no Admin tab; Admin stays reachable
                        // from the head of every section.
                        selectedIndex: selected < destinations.length
                            ? selected
                            : 0,
                        onDestinationSelected: _select,
                        destinations: destinations,
                      );
                    },
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Builds with every change of the controller and of the selected section.
class _ShellBuilder extends StatefulWidget {
  const _ShellBuilder({
    required this.controller,
    required this.selection,
    required this.builder,
  });
  final AppController controller;
  final ValueNotifier<int> selection;
  final Widget Function(BuildContext context, int selected) builder;

  @override
  State<_ShellBuilder> createState() => _ShellBuilderState();
}

class _ShellBuilderState extends State<_ShellBuilder> {
  late Listenable _changes = _listenable;

  Listenable get _listenable =>
      Listenable.merge([widget.controller, widget.selection]);

  @override
  void didUpdateWidget(_ShellBuilder oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller ||
        oldWidget.selection != widget.selection) {
      _changes = _listenable;
    }
  }

  @override
  Widget build(BuildContext context) => VisibleListenableBuilder(
    listenable: _changes,
    builder: (context, _) => widget.builder(context, widget.selection.value),
  );
}

/// The sections themselves, of which one shows.
class _ShellSections extends StatefulWidget {
  const _ShellSections({
    required this.controller,
    required this.selection,
    required this.wide,
    required this.sections,
  });
  final AppController controller;
  final ValueNotifier<int> selection;
  final bool wide;
  final List<WidgetBuilder> sections;

  @override
  State<_ShellSections> createState() => _ShellSectionsState();
}

class _ShellSectionsState extends State<_ShellSections> {
  /// Counts the controller's changes, so that a [SectionSlot] shown again
  /// knows whether it still has to catch up.
  int _revision = 0;

  void _changed() => _revision++;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_changed);
  }

  @override
  void didUpdateWidget(_ShellSections oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_changed);
      widget.controller.addListener(_changed);
      _revision++;
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _ShellBuilder(
    controller: widget.controller,
    selection: widget.selection,
    builder: (context, selected) {
      // Wide screens have Admin as a section, for those who may see it.
      final admin = widget.wide && widget.controller.user?.isAdmin == true;
      final count = widget.sections.length - (admin ? 0 : 1);
      final shown = selected < count ? selected : 0;
      return SectionStack(
        index: shown,
        children: [
          for (var i = 0; i < count; i++)
            SectionSlot(
              active: i == shown,
              revision: _revision,
              builder: _ownHead.contains(i)
                  ? widget.sections[i]
                  : (context) =>
                        _StandInHead(child: widget.sections[i](context)),
            ),
        ],
      );
    },
  );
}

/// Sections that bring their own [StageHeader].
final _ownHead = {
  AppSection.today.index,
  AppSection.scripts.index,
  AppSection.messages.index,
  AppSection.me.index,
  AppSection.admin.index,
};

/// The head above a section that does not bring its own [StageHeader] yet.
class _StandInHead extends StatelessWidget {
  const _StandInHead({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Padding(
        padding: EdgeInsets.symmetric(horizontal: StageSpace.page(context)),
        child: const StageHeader(Brand.name),
      ),
      Expanded(
        child: MediaQuery.removePadding(
          context: context,
          removeTop: true,
          child: child,
        ),
      ),
    ],
  );
}

/// Gives the [StageHeader] of every section what belongs to the whole app:
/// the logo, the sync state while something waits and, on phones, Admin.
class _ShellHead extends StatefulWidget {
  const _ShellHead({
    required this.controller,
    required this.wide,
    required this.onAdmin,
    required this.child,
  });
  final AppController controller;
  final bool wide;
  final VoidCallback onAdmin;
  final Widget child;

  @override
  State<_ShellHead> createState() => _ShellHeadState();
}

class _ShellHeadState extends State<_ShellHead> {
  Object? _state;
  List<Widget> _actions = const [];

  // Wide screens have the logo on the rail.
  late Widget _logo = _buildLogo();
  Widget _buildLogo() => widget.wide
      ? const SizedBox.shrink()
      : HeaderLogo(controller: widget.controller, size: StageHeader.logoSize);

  @override
  void didUpdateWidget(_ShellHead oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller ||
        oldWidget.wide != widget.wide) {
      _state = null;
      _logo = _buildLogo();
    }
  }

  @override
  Widget build(BuildContext context) => VisibleListenableBuilder(
    listenable: widget.controller,
    child: widget.child,
    builder: (context, child) {
      final c = widget.controller;
      // Failed changes have a notice of their own ([ShellNotice]).
      final sync = c.isOffline || c.pendingCount > 0;
      final admin = !widget.wide && c.user?.isAdmin == true;
      // The same widgets as long as they show the same: the heads of all
      // sections build again with every new list.
      final state = (
        sync ? syncStatusLabel(c) : null,
        c.failedCount,
        admin ? c.openRegistrationCount : null,
      );
      if (state != _state) {
        _state = state;
        _actions = [
          if (sync) SyncStatusButton(controller: c),
          if (admin)
            AdminShortcutButton(controller: c, onPressed: widget.onAdmin),
        ];
      }
      return StageHeaderScope(logo: _logo, actions: _actions, child: child!);
    },
  );
}

/// The thin line at the top while the app loads because of the person. It
/// lies above the sections, so it never moves them.
class _BusyLine extends StatelessWidget {
  const _BusyLine({required this.controller});
  final AppController controller;

  @override
  Widget build(BuildContext context) => Positioned(
    top: MediaQuery.paddingOf(context).top,
    left: 0,
    right: 0,
    child: VisibleListenableBuilder(
      listenable: controller,
      builder: (context, _) => controller.busy && !controller.isDemo
          ? const RepaintBoundary(child: LinearProgressIndicator(minHeight: 2))
          : const SizedBox.shrink(),
    ),
  );
}

/// The system's inset at the bottom where no bar covers it.
class _BottomInset extends StatelessWidget {
  const _BottomInset();

  @override
  Widget build(BuildContext context) =>
      SizedBox(height: MediaQuery.viewPaddingOf(context).bottom);
}

/// The admin hub as its own page, opened from the head of a phone's pages.
class AdminSectionPage extends StatelessWidget {
  const AdminSectionPage({super.key, required this.controller});
  final AppController controller;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Admin')),
    body: VisibleListenableBuilder(
      listenable: controller,
      builder: (context, _) =>
          ManagementScreen(controller: controller, embedded: true),
    ),
  );
}

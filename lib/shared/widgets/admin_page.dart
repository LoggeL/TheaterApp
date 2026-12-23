import 'package:flutter/material.dart';

import '../../app/theme/stage_tokens.dart';
import '../../core/account_permissions.dart';
import '../../core/app_controller.dart';
import '../feedback.dart';
import '../layout/breakpoints.dart';
import 'bottom_action_bar.dart';
import 'visible_listenable_builder.dart';

/// The frame of every management page: app bar and [body], shown only to
/// those with the right to open it. Rebuilds with the [controller], but not
/// while another page covers it.
class AdminScaffold extends StatelessWidget {
  const AdminScaffold({
    super.key,
    required this.controller,
    required this.title,
    required this.body,
    this.actions,
    this.floatingActionButton,
    this.bottomBar,
    this.permission,
    this.allowed,
  });
  final AppController controller;
  final String title;
  final WidgetBuilder body;
  final List<Widget>? actions;

  /// The page's create action, shown only to those allowed to open the page.
  final Widget? floatingActionButton;

  /// Stays below [body], above the keyboard; shown like
  /// [floatingActionButton].
  final Widget? bottomBar;

  /// The right that opens the page (e.g. `events`); admins only when not set.
  final String? permission;

  /// Overrides [permission], e.g. `true` for an editor open to every member.
  final bool? allowed;

  bool get _allowed {
    if (allowed != null) return allowed!;
    final user = controller.user;
    return permission == null
        ? user?.isAdmin == true
        : user?.can(permission!) == true;
  }

  @override
  Widget build(BuildContext context) => VisibleListenableBuilder(
    listenable: controller,
    builder: (context, _) => Scaffold(
      appBar: AppBar(title: Text(title), actions: actions),
      floatingActionButton: _allowed ? floatingActionButton : null,
      bottomNavigationBar: _allowed && bottomBar != null
          ? AboveKeyboard(child: bottomBar!)
          : null,
      body: _allowed
          ? body(context)
          : Center(
              child: Text(
                permission == null
                    ? 'Admin-Zugang erforderlich.'
                    : missingPermissionText(permission!),
              ),
            ),
    ),
  );
}

/// A management page of [children] or lazily built [slivers]. For lists with
/// search and filters use `AdminListPage`, for forms `EditorPage`.
class AdminPage extends StatelessWidget {
  const AdminPage({
    super.key,
    required this.controller,
    required this.title,
    this.children,
    this.slivers,
    this.actions,
    this.floatingActionButton,
    this.onRefresh,
    this.permission,
  }) : assert(
         (children != null) != (slivers != null),
         'Provide either children or slivers.',
       );
  final AppController controller;
  final String title;
  final List<Widget> Function(BuildContext)? children;

  /// Optional sliver builder for long lists that benefit from lazy
  /// `SliverList.builder` virtualization.
  final List<Widget> Function(BuildContext)? slivers;
  final List<Widget>? actions;

  /// See [AdminScaffold.floatingActionButton].
  final Widget? floatingActionButton;

  /// See [AdminScaffold.permission].
  final String? permission;

  /// Pull to refresh; refreshes the snapshot when not set.
  final Future<void> Function()? onRefresh;

  @override
  Widget build(BuildContext context) => AdminScaffold(
    controller: controller,
    title: title,
    actions: actions,
    floatingActionButton: floatingActionButton,
    permission: permission,
    body: (context) {
      final side = StageSpace.page(context);
      return Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: Breakpoints.readablePage),
          child: RefreshIndicator(
            onRefresh:
                onRefresh ?? () => refreshWithFeedback(context, controller),
            child: slivers != null
                ? CustomScrollView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    slivers: slivers!(context),
                  )
                : ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    // Room below the last card for the create button.
                    padding: EdgeInsets.fromLTRB(
                      side,
                      StageSpace.m,
                      side,
                      (floatingActionButton == null ? StageSpace.xxl : 96) +
                          MediaQuery.paddingOf(context).bottom,
                    ),
                    children: children!(context),
                  ),
          ),
        ),
      );
    },
  );
}

import 'package:flutter/material.dart';

import '../../app/theme/stage_tokens.dart';
import '../../core/app_controller.dart';
import '../feedback.dart';
import '../layout/content_width.dart';
import 'page_header.dart';
import 'row_sheet.dart';

/// Side margin that keeps a list readable on wide screens while the whole
/// width scrolls.
double listMargin(BuildContext context) =>
    pagePadding(context, maxWidth: 760).left;

/// The scrolling page around lists of messages and polls: an optional [head]
/// that scrolls along, the list's [slivers] and pulling down to refresh.
class ListPage extends StatelessWidget {
  const ListPage({
    super.key,
    required this.controller,
    required this.slivers,
    this.appBar,
    this.head,
    this.floatingActionButton,
  });
  final AppController controller;
  final List<Widget> slivers;
  final PreferredSizeWidget? appBar;
  final Widget? head, floatingActionButton;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: appBar,
    floatingActionButton: floatingActionButton,
    body: RefreshIndicator(
      onRefresh: () => refreshWithFeedback(context, controller),
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          if (head != null) ListBox(child: head!),
          ...slivers,
          const SliverToBoxAdapter(child: SizedBox(height: 96)),
        ],
      ),
    ),
  );
}

/// A single box between the lists of a [ListPage], within its margins.
class ListBox extends StatelessWidget {
  const ListBox({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => SliverPadding(
    padding: EdgeInsets.symmetric(horizontal: listMargin(context)),
    sliver: SliverToBoxAdapter(child: child),
  );
}

/// A heading and its lazily built rows; nothing without entries.
class ListSection<T> extends StatelessWidget {
  const ListSection({
    super.key,
    required this.title,
    required this.entries,
    required this.row,
    this.count,
    this.top = StageSpace.xl,
  });
  final String title;
  final List<T> entries;
  final Widget Function(T entry) row;
  final int? count;
  final double top;

  @override
  Widget build(BuildContext context) => entries.isEmpty
      ? const SliverToBoxAdapter()
      : SliverMainAxisGroup(
          slivers: [
            ListBox(
              child: SectionHead(title, count: count, top: top),
            ),
            SliverRowSheet.builder(
              padding: EdgeInsets.symmetric(horizontal: listMargin(context)),
              itemCount: entries.length,
              itemBuilder: (context, i) => row(entries[i]),
            ),
          ],
        );
}

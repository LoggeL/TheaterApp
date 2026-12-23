import 'package:flutter/material.dart';

import '../../app/theme/stage_tokens.dart';
import '../layout/breakpoints.dart';
import 'whole_words.dart';

/// Side margin that centers a column of at most [maxWidth] on a page that is
/// [width] wide. Unlike `pagePadding` it goes by the page, not by the window:
/// beside the section rail the column keeps its full width.
double pageSide(double width, {double maxWidth = Breakpoints.readableWidth}) {
  final margin = StageSpace.pageForWidth(width);
  return width > maxWidth + 2 * margin ? (width - maxWidth) / 2 : margin;
}

/// The body of a page below an app bar: a list of blocks in readable width
/// that scrolls across the whole page, with pull to refresh on request.
class PageList extends StatelessWidget {
  const PageList({
    super.key,
    required this.children,
    this.onRefresh,
    this.controller,
    this.maxWidth = Breakpoints.readableWidth,
  });
  final List<Widget> children;
  final Future<void> Function()? onRefresh;
  final ScrollController? controller;
  final double maxWidth;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final side = pageSide(constraints.maxWidth, maxWidth: maxWidth);
      final list = ListView(
        controller: controller,
        physics: onRefresh == null
            ? null
            : const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
          side,
          StageSpace.s,
          side,
          StageSpace.xxl + MediaQuery.paddingOf(context).bottom,
        ),
        children: children,
      );
      return onRefresh == null
          ? list
          : RefreshIndicator(onRefresh: onRefresh!, child: list);
    },
  );
}

/// Like [PageList] for pages with long lists: [slivers] get the side margin
/// that centers them, so that chips and pictures may reach beyond it.
class PageSlivers extends StatelessWidget {
  const PageSlivers({
    super.key,
    required this.slivers,
    this.onRefresh,
    this.controller,
    this.maxWidth = Breakpoints.readableWidth,
  });
  final List<Widget> Function(EdgeInsets margin) slivers;
  final Future<void> Function()? onRefresh;
  final ScrollController? controller;
  final double maxWidth;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final side = pageSide(constraints.maxWidth, maxWidth: maxWidth);
      final view = CustomScrollView(
        controller: controller,
        physics: onRefresh == null
            ? null
            : const AlwaysScrollableScrollPhysics(),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        slivers: [
          const SliverToBoxAdapter(child: SizedBox(height: StageSpace.s)),
          ...slivers(EdgeInsets.symmetric(horizontal: side)),
          SliverToBoxAdapter(
            child: SizedBox(
              height: StageSpace.xxl + MediaQuery.paddingOf(context).bottom,
            ),
          ),
        ],
      );
      return onRefresh == null
          ? view
          : RefreshIndicator(onRefresh: onRefresh!, child: view);
    },
  );
}

/// One or two quiet lines below the block they explain.
class PageNote extends StatelessWidget {
  const PageNote(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(2, StageSpace.s, 2, 0),
    child: Text(
      text,
      style: StageText.note.copyWith(
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    ),
  );
}

/// Running text as an entry of a `RowSheet`.
class SheetText extends StatelessWidget {
  const SheetText(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(StageSpace.l),
    child: WholeText(text, style: Theme.of(context).textTheme.bodyMedium!),
  );
}

import 'package:flutter/material.dart';

/// Shows one of several [pages] and keeps the others as they were left,
/// scrolled where they were. A page is built when it is shown first.
class KeptPages<T> extends StatefulWidget {
  const KeptPages({
    super.key,
    required this.pages,
    required this.shown,
    required this.builder,
  });
  final Iterable<T> pages;
  final T shown;
  final Widget Function(BuildContext context, T page) builder;

  @override
  State<KeptPages<T>> createState() => _KeptPagesState<T>();
}

class _KeptPagesState<T> extends State<KeptPages<T>> {
  final _visited = <T>{};

  @override
  Widget build(BuildContext context) {
    _visited.add(widget.shown);
    return Stack(
      children: [
        for (final page in widget.pages)
          if (_visited.contains(page))
            Positioned.fill(
              key: ValueKey(page),
              child: Offstage(
                offstage: page != widget.shown,
                // What is hidden neither moves nor follows the script.
                child: TickerMode(
                  enabled: page == widget.shown,
                  child: ExcludeFocus(
                    excluding: page != widget.shown,
                    child: widget.builder(context, page),
                  ),
                ),
              ),
            ),
      ],
    );
  }
}

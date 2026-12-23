import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// The shell's sections in one place, of which only the one at [index]
/// shows.
///
/// Unlike an [IndexedStack] it leaves the hidden ones alone: they are laid
/// out again once they show, not with every step of the keyboard or of a
/// window being resized.
class SectionStack extends Stack {
  const SectionStack({super.key, required this.index, super.children})
    : super(fit: StackFit.expand, clipBehavior: Clip.none);
  final int index;

  @override
  RenderSectionStack createRenderObject(BuildContext context) =>
      RenderSectionStack(
        index: index,
        textDirection: Directionality.maybeOf(context),
      );

  @override
  void updateRenderObject(
    BuildContext context,
    RenderSectionStack renderObject,
  ) => renderObject
    ..index = index
    ..textDirection = Directionality.maybeOf(context);

  @override
  MultiChildRenderObjectElement createElement() => _SectionStackElement(this);
}

class _SectionStackElement extends MultiChildRenderObjectElement {
  _SectionStackElement(SectionStack super.widget);

  @override
  void debugVisitOnstageChildren(ElementVisitor visitor) {
    if (children.isNotEmpty) {
      visitor(children.elementAt((widget as SectionStack).index));
    }
  }
}

class RenderSectionStack extends RenderIndexedStack {
  RenderSectionStack({required int super.index, super.textDirection})
    : super(fit: StackFit.expand, clipBehavior: Clip.none);

  @override
  void performLayout() {
    size = constraints.biggest;
    var child = firstChild;
    for (var i = 0; child != null; i++) {
      if (i == index) child.layout(BoxConstraints.tight(size));
      child = childAfter(child);
    }
  }
}

/// One section of the shell. A section is built the first time it is shown,
/// so the first frame builds only the start section. Hidden sections keep
/// their state but pause: their tickers stop, and the shell's rebuilds pass
/// them by until they are shown again. Revisiting a section without any
/// controller changes reuses the cached subtree without rebuilding it.
class SectionSlot extends StatefulWidget {
  const SectionSlot({
    super.key,
    required this.active,
    required this.revision,
    required this.builder,
  });
  final bool active;
  final int revision;
  final WidgetBuilder builder;
  @override
  State<SectionSlot> createState() => _SectionSlotState();
}

class _SectionSlotState extends State<SectionSlot> {
  Widget? _shown;
  int _builtRevision = -1;

  @override
  Widget build(BuildContext context) {
    // Inactive tabs do not even allocate their child widget tree; passing the
    // cached widget instance makes Flutter skip the hidden subtree, and
    // revisiting an unchanged tab skips rebuilding it completely.
    if (widget.active &&
        (_shown == null || _builtRevision != widget.revision)) {
      _shown = QuietMediaQuery(
        child: RepaintBoundary(child: widget.builder(context)),
      );
      _builtRevision = widget.revision;
    }
    final child = _shown;
    if (child == null) return const SizedBox.shrink();
    return TickerMode(
      enabled: widget.active,
      child: ExcludeFocus(excluding: !widget.active, child: child),
    );
  }
}

/// Brings the list of the section shown below [context] back to its start.
/// From far down it jumps most of the way: nobody can read what passes, and
/// every row on it would have to be built.
void scrollSectionToStart(BuildContext context) {
  ScrollPosition? list;
  void visit(Element element) {
    if (list != null) return;
    final widget = element.widget;
    if (widget is SectionSlot && !widget.active) return;
    if (element is StatefulElement) {
      final state = element.state;
      if (state is ScrollableState && state.position.axis == Axis.vertical) {
        list = state.position;
        return;
      }
    }
    element.visitChildren(visit);
  }

  context.visitChildElements(visit);
  final position = list;
  if (position == null || position.pixels <= position.minScrollExtent) return;
  if (MediaQuery.disableAnimationsOf(context)) {
    position.jumpTo(position.minScrollExtent);
    return;
  }
  final near = position.minScrollExtent + position.viewportDimension;
  if (position.pixels > near) position.jumpTo(near);
  position.animateTo(
    position.minScrollExtent,
    duration: const Duration(milliseconds: 250),
    curve: Curves.easeOutCubic,
  );
}

/// Holds back changes of the window while [child] is hidden (its
/// [TickerMode] is off): the keyboard opening above it would otherwise
/// build every page and section below anew, step by step.
class QuietMediaQuery extends StatefulWidget {
  const QuietMediaQuery({
    super.key,
    required this.child,
    this.removeBottom = false,
    this.addTop = 0,
  });
  final Widget child;

  /// Whatever takes the bottom, the system's inset or the keyboard, is dealt
  /// with around [child].
  final bool removeBottom;

  /// Air above [child] beside the system's top inset.
  final double addTop;

  @override
  State<QuietMediaQuery> createState() => _QuietMediaQueryState();
}

class _QuietMediaQueryState extends State<QuietMediaQuery> {
  MediaQueryData? _data;

  @override
  Widget build(BuildContext context) {
    final data = MediaQuery.of(context);
    if (_data == null || TickerMode.valuesOf(context).enabled) {
      _data = widget.removeBottom
          ? data
                .removeViewInsets(removeBottom: true)
                .removeViewPadding(removeBottom: true)
          : data;
      if (widget.addTop > 0) {
        _data = _data!.copyWith(
          padding: _data!.padding + EdgeInsets.only(top: widget.addTop),
        );
      }
    }
    return MediaQuery(data: _data!, child: widget.child);
  }
}

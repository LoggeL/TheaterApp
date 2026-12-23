import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// A [ListenableBuilder] that skips rebuilds while its subtree is hidden.
///
/// Hidden means [TickerMode] is off: an inactive tab of the app shell or a
/// page covered by another route. Changes in the meantime are remembered and
/// applied with a single rebuild once the subtree is shown again; without a
/// change, hiding and showing rebuild nothing.
class VisibleListenableBuilder extends StatefulWidget {
  const VisibleListenableBuilder({
    super.key,
    required this.listenable,
    required this.builder,
    this.child,
  });
  final Listenable listenable;
  final TransitionBuilder builder;
  final Widget? child;
  @override
  State<VisibleListenableBuilder> createState() =>
      _VisibleListenableBuilderState();
}

class _VisibleListenableBuilderState extends State<VisibleListenableBuilder> {
  /// Listened to instead of `TickerMode.valuesOf`, which would rebuild on
  /// every hiding and showing.
  ValueListenable<TickerModeData>? _ticker;
  bool _missed = false;

  @override
  void initState() {
    super.initState();
    widget.listenable.addListener(_changed);
  }

  @override
  void didUpdateWidget(VisibleListenableBuilder oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.listenable != widget.listenable) {
      oldWidget.listenable.removeListener(_changed);
      widget.listenable.addListener(_changed);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _follow();
  }

  @override
  void activate() {
    super.activate();
    _follow();
  }

  void _follow() {
    final next = TickerMode.getValuesNotifier(context);
    if (next == _ticker) return;
    _ticker?.removeListener(_shown);
    _ticker = next..addListener(_shown);
  }

  @override
  void dispose() {
    _ticker?.removeListener(_shown);
    widget.listenable.removeListener(_changed);
    super.dispose();
  }

  void _shown() {
    if (_missed && _ticker!.value.enabled) setState(() {});
  }

  void _changed() {
    if (_ticker!.value.enabled) {
      setState(() {});
    } else {
      _missed = true;
    }
  }

  @override
  Widget build(BuildContext context) {
    _missed = false;
    return widget.builder(context, widget.child);
  }
}

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// Builds again when [on] tells of something and [what] is different from
/// before. The editor tells of every new line; most of what stands around
/// the manuscript looks the same after it.
class Watch extends StatefulWidget {
  const Watch({
    super.key,
    required this.on,
    required this.what,
    required this.builder,
  });
  final Listenable on;

  /// Everything the builder shows.
  final List<Object?> Function() what;
  final WidgetBuilder builder;

  @override
  State<Watch> createState() => _WatchState();
}

class _WatchState extends State<Watch> {
  late List<Object?> _seen;

  @override
  void initState() {
    super.initState();
    _seen = widget.what();
    widget.on.addListener(_look);
  }

  @override
  void didUpdateWidget(Watch oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.on != widget.on) {
      oldWidget.on.removeListener(_look);
      widget.on.addListener(_look);
    }
    _seen = widget.what();
  }

  @override
  void dispose() {
    widget.on.removeListener(_look);
    super.dispose();
  }

  void _look() {
    final now = widget.what();
    if (!listEquals(now, _seen)) setState(() => _seen = now);
  }

  @override
  Widget build(BuildContext context) => widget.builder(context);
}

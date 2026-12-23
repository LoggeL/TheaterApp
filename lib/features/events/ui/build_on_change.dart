import 'package:flutter/widgets.dart';

/// Builds [builder] again only when [on] changes. A page follows every
/// notification of the controller; most of them change nothing it shows.
///
/// [on] is compared by value, so pass a record of everything the part shows
/// that does not come from its context. Callbacks inside keep what they
/// captured until then: let them look up what may have changed meanwhile.
class BuildOnChange extends StatefulWidget {
  const BuildOnChange({super.key, required this.on, required this.builder});
  final Object? on;
  final WidgetBuilder builder;

  @override
  State<BuildOnChange> createState() => _BuildOnChangeState();
}

class _BuildOnChangeState extends State<BuildOnChange> {
  Widget? _built;

  @override
  void didUpdateWidget(BuildOnChange oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.on != widget.on) _built = null;
  }

  // Theme, text size and the like, as far as the builder reads them.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _built = null;
  }

  @override
  void reassemble() {
    super.reassemble();
    _built = null;
  }

  // The same instance again: the framework stops there.
  @override
  Widget build(BuildContext context) => _built ??= widget.builder(context);
}

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// Keeps what [builder] made until [value], the theme or the screen size
/// changes: a list does not rebuild because the controller reports something
/// that leaves its data alone, e.g. a lost connection.
///
/// [KeptPart] does the same without a widget of its own.
class Kept extends StatefulWidget {
  const Kept({super.key, required this.value, required this.builder});
  final Object value;
  final WidgetBuilder builder;

  @override
  State<Kept> createState() => _KeptState();
}

class _KeptState extends State<Kept> {
  Widget? _child;

  @override
  void didUpdateWidget(Kept oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value) _child = null;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _child = null;
  }

  @override
  void reassemble() {
    super.reassemble();
    _child = null;
  }

  @override
  Widget build(BuildContext context) => _child ??= widget.builder(context);
}

/// Hands out the same widget again while what it shows stays the same.
///
/// A page hears of every change of the controller, also of those that concern
/// another part or none at all (a preference, the progress of a sync).
/// Flutter leaves out a subtree whose widget is the same instance, so only
/// the parts with something new are built.
///
/// A field of the page's state, for parts that need no `context` of their
/// own; [Kept] is the same as a widget.
class KeptPart {
  List<Object?>? _shows;
  Widget? _widget;

  /// The widget for [shows], the values it depends on; [build] only runs when
  /// one of them changed. Values are compared with `==`: list the shown
  /// fields rather than models that are parsed anew with every sync.
  Widget call(List<Object?> shows, Widget Function() build) {
    final kept = _widget;
    if (kept != null && listEquals(shows, _shows)) return kept;
    _shows = shows;
    return _widget = build();
  }
}

import 'package:flutter/material.dart';

/// For what opens by itself where something else was just answered: takes no
/// taps for a moment after [settle] has turned on, so that a double tap does
/// not answer it as well. Looks the same meanwhile.
class SettleTaps extends StatefulWidget {
  const SettleTaps({super.key, required this.settle, required this.child});
  final bool settle;
  final Widget child;
  @override
  State<SettleTaps> createState() => _SettleTapsState();
}

class _SettleTapsState extends State<SettleTaps>
    with SingleTickerProviderStateMixin {
  AnimationController? _wait;

  @override
  void initState() {
    super.initState();
    if (widget.settle) _start();
  }

  @override
  void didUpdateWidget(SettleTaps oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.settle && !oldWidget.settle) _start();
  }

  void _start() {
    _wait ??=
        AnimationController(
          vsync: this,
          duration: const Duration(milliseconds: 400),
          // Not a movement: as long for people who turned those off.
          animationBehavior: AnimationBehavior.preserve,
        )..addStatusListener((status) {
          if (status.isCompleted && mounted) setState(() {});
        });
    _wait!.forward(from: 0);
  }

  @override
  void dispose() {
    _wait?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    ignoring: _wait != null && !_wait!.isCompleted,
    child: widget.child,
  );
}

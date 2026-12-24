import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../kit/kit.dart';

/// What is being dragged.
sealed class Carried {
  const Carried(this.id);
  final String id;
}

class CarriedStep extends Carried {
  const CarriedStep(super.id);
}

class CarriedStrand extends Carried {
  const CarriedStrand(super.id);
}

/// Lets one take a card along: with the mouse at once, with a finger after
/// holding it, so that the page can still be scrolled there. A [handle] is
/// there for nothing else and goes along at once.
class Carry extends StatelessWidget {
  const Carry({
    super.key,
    required this.what,
    required this.label,
    this.handle = false,
    required this.onStart,
    this.onMove,
    required this.onEnd,
    required this.child,
  });

  /// Null while it cannot be moved.
  final Carried? what;

  /// Goes along with the pointer.
  final String label;
  final bool handle;
  final VoidCallback onStart, onEnd;
  final ValueChanged<Offset>? onMove;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final what = this.what;
    final feedback = _Feedback(label);
    void moved(DragUpdateDetails details) =>
        onMove?.call(details.globalPosition);
    if (handle) {
      return Draggable<Carried>(
        data: what,
        maxSimultaneousDrags: what == null ? 0 : 1,
        dragAnchorStrategy: pointerDragAnchorStrategy,
        onDragStarted: onStart,
        onDragUpdate: moved,
        onDragEnd: (_) => onEnd(),
        feedback: feedback,
        child: child,
      );
    }
    return _ByTouch(
      data: what,
      maxSimultaneousDrags: what == null ? 0 : 1,
      onDragStarted: onStart,
      onDragUpdate: moved,
      onDragEnd: (_) => onEnd(),
      feedback: feedback,
      child: _ByMouse(
        data: what,
        maxSimultaneousDrags: what == null ? 0 : 1,
        onDragStarted: onStart,
        onDragUpdate: moved,
        onDragEnd: (_) => onEnd(),
        feedback: feedback,
        child: child,
      ),
    );
  }
}

const _pointers = {PointerDeviceKind.mouse, PointerDeviceKind.trackpad};

class _ByMouse extends Draggable<Carried> {
  const _ByMouse({
    super.data,
    super.maxSimultaneousDrags,
    super.onDragStarted,
    super.onDragUpdate,
    super.onDragEnd,
    required super.feedback,
    required super.child,
  }) : super(dragAnchorStrategy: pointerDragAnchorStrategy);

  @override
  MultiDragGestureRecognizer createRecognizer(
    GestureMultiDragStartCallback onStart,
  ) =>
      ImmediateMultiDragGestureRecognizer(supportedDevices: _pointers)
        ..onStart = onStart;
}

class _ByTouch extends LongPressDraggable<Carried> {
  const _ByTouch({
    super.data,
    super.maxSimultaneousDrags,
    super.onDragStarted,
    super.onDragUpdate,
    super.onDragEnd,
    required super.feedback,
    required super.child,
  }) : super(dragAnchorStrategy: pointerDragAnchorStrategy);

  @override
  DelayedMultiDragGestureRecognizer createRecognizer(
    GestureMultiDragStartCallback onStart,
  ) =>
      DelayedMultiDragGestureRecognizer(
          delay: delay,
          supportedDevices: PointerDeviceKind.values.toSet().difference(
            _pointers,
          ),
        )
        ..onStart = (position) {
          final drag = onStart(position);
          if (drag != null && hapticFeedbackOnStart) {
            HapticFeedback.selectionClick();
          }
          return drag;
        };
}

class _Feedback extends StatelessWidget {
  const _Feedback(this.label);
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Transform.translate(
      offset: const Offset(-14, -14),
      child: Material(
        elevation: 6,
        borderRadius: StageRadius.controlAll,
        color: theme.cardTheme.color,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 240),
          child: Padding(
            padding: const EdgeInsets.all(StageSpace.m),
            child: Text(
              label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: StageText.row.copyWith(
                fontSize: 14,
                color: theme.colorScheme.onSurface,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

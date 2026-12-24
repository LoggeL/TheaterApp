import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../kit/kit.dart';

/// Takes a page along: with the mouse at once, with a finger after a long
/// press, as the list scrolls otherwise.
class PageDrag extends StatefulWidget {
  const PageDrag({
    super.key,
    required this.id,
    required this.title,
    required this.onStart,
    required this.onMove,
    required this.onEnd,
    required this.child,
  });
  final String id, title;
  final VoidCallback onStart, onEnd;
  final ValueChanged<Offset> onMove;
  final Widget child;

  @override
  State<PageDrag> createState() => _PageDragState();
}

/// Stays while the page is on its way: the list scrolls below it, and a row
/// that is gone would never hear of the end.
class _PageDragState extends State<PageDrag>
    with AutomaticKeepAliveClientMixin {
  bool _underWay = false;

  @override
  bool get wantKeepAlive => _underWay;

  void _started() {
    _underWay = true;
    updateKeepAlive();
    widget.onStart();
  }

  void _ended(DraggableDetails _) {
    _underWay = false;
    updateKeepAlive();
    widget.onEnd();
  }

  @override
  void dispose() {
    // Somebody else has deleted it meanwhile.
    if (_underWay) {
      final end = widget.onEnd;
      WidgetsBinding.instance.addPostFrameCallback((_) => end());
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final along = _Along(title: widget.title);
    void moved(DragUpdateDetails details) =>
        widget.onMove(details.globalPosition);
    return _MouseDrag(
      data: widget.id,
      dragAnchorStrategy: pointerDragAnchorStrategy,
      onDragStarted: _started,
      onDragUpdate: moved,
      onDragEnd: _ended,
      feedback: along,
      child: _TouchDrag(
        data: widget.id,
        dragAnchorStrategy: pointerDragAnchorStrategy,
        onDragStarted: _started,
        onDragUpdate: moved,
        onDragEnd: _ended,
        feedback: along,
        child: widget.child,
      ),
    );
  }
}

class _Along extends StatelessWidget {
  const _Along({required this.title});
  final String title;

  @override
  Widget build(BuildContext context) => Transform.translate(
    offset: const Offset(-20, -20),
    child: Material(
      elevation: 6,
      borderRadius: StageRadius.controlAll,
      color: Theme.of(context).cardTheme.color,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 260),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: StageSpace.l,
            vertical: StageSpace.m,
          ),
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: StageText.row.copyWith(
              fontSize: 15,
              color: Theme.of(context).colorScheme.onSurface,
            ),
          ),
        ),
      ),
    ),
  );
}

class _TouchDrag extends LongPressDraggable<String> {
  const _TouchDrag({
    super.data,
    super.dragAnchorStrategy,
    super.onDragStarted,
    super.onDragUpdate,
    super.onDragEnd,
    required super.feedback,
    required super.child,
  });

  @override
  DelayedMultiDragGestureRecognizer createRecognizer(
    GestureMultiDragStartCallback onStart,
  ) =>
      DelayedMultiDragGestureRecognizer(
          delay: delay,
          supportedDevices: const {
            PointerDeviceKind.touch,
            PointerDeviceKind.stylus,
            PointerDeviceKind.invertedStylus,
            PointerDeviceKind.unknown,
          },
        )
        ..onStart = (position) {
          final drag = onStart(position);
          if (drag != null) HapticFeedback.selectionClick();
          return drag;
        };
}

class _MouseDrag extends Draggable<String> {
  const _MouseDrag({
    super.data,
    super.dragAnchorStrategy,
    super.onDragStarted,
    super.onDragUpdate,
    super.onDragEnd,
    required super.feedback,
    required super.child,
  });

  @override
  MultiDragGestureRecognizer createRecognizer(
    GestureMultiDragStartCallback onStart,
  ) => _MouseRecognizer()..onStart = onStart;
}

/// Lets go of a click that trembles a little, which a drag would swallow.
class _MouseRecognizer extends MultiDragGestureRecognizer {
  _MouseRecognizer()
    : super(debugOwner: null, supportedDevices: {PointerDeviceKind.mouse});

  @override
  MultiDragPointerState createNewPointerState(PointerDownEvent event) =>
      _MousePointer(event.position, event.kind, gestureSettings);

  @override
  String get debugDescription => 'page drag';
}

class _MousePointer extends MultiDragPointerState {
  _MousePointer(super.initialPosition, super.kind, super.gestureSettings);

  static const _slop = 6.0;

  @override
  void checkForResolutionAfterMove() {
    if (pendingDelta!.distance > _slop) {
      resolve(GestureDisposition.accepted);
    }
  }

  @override
  void accepted(GestureMultiDragStartCallback starter) =>
      starter(initialPosition);
}

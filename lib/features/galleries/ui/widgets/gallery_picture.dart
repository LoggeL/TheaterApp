import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../../../core/app_controller.dart';
import '../../../../shared/widgets/protected_image.dart';

/// Leaves pictures empty while a swipe carries them past faster than one
/// and a half screens per second; they load once it slows down.
class PictureScrollPhysics extends AlwaysScrollableScrollPhysics {
  const PictureScrollPhysics({super.parent});

  @override
  PictureScrollPhysics applyTo(ScrollPhysics? ancestor) =>
      PictureScrollPhysics(parent: buildParent(ancestor));

  @override
  bool recommendDeferredLoading(
    double velocity,
    ScrollMetrics metrics,
    BuildContext context,
  ) => velocity.abs() > metrics.viewportDimension * 1.5;
}

/// A picture that fills its place in a scrolling page: a plain surface while
/// a fast swipe carries it past. When it loads is up to the controller, which
/// takes a few at a time and leaves out those out of view by their turn.
class GalleryPicture extends StatefulWidget {
  const GalleryPicture({
    super.key,
    required this.controller,
    required this.path,
    required this.decodeWidth,
  });
  final AppController controller;
  final String path;
  final int decodeWidth;

  @override
  State<GalleryPicture> createState() => _GalleryPictureState();
}

class _GalleryPictureState extends State<GalleryPicture> {
  bool _loading = false, _asked = false;

  /// Counts the paths shown, so that a late frame does not ask for an old one.
  int _turn = 0;

  // Not in initState: asking looks up the scrolling page.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_asked) return;
    _asked = true;
    _ask();
  }

  @override
  void didUpdateWidget(GalleryPicture oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.path == widget.path) return;
    _turn++;
    _ask();
  }

  /// Decides for the build that follows.
  void _ask() {
    _loading = !_passing || widget.controller.cachedMedia(widget.path) != null;
    if (!_loading) _askLater();
  }

  bool get _passing => Scrollable.recommendDeferredLoadingForContext(context);

  /// How long the page has to rest after a fast swipe: a finger that only
  /// touches it for the next swipe stops it for a moment, too.
  static const _rest = Duration(milliseconds: 100);

  void _askLater([Duration? restingSince]) {
    final turn = _turn;
    SchedulerBinding.instance.scheduleFrameCallback((now) {
      if (!mounted || turn != _turn) return;
      if (_passing) return _askLater();
      final since = restingSince ?? now;
      if (now - since < _rest) return _askLater(since);
      setState(() => _loading = true);
    });
  }

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: Theme.of(context).colorScheme.surfaceContainerHighest,
    child: _loading
        ? ProtectedImage(
            controller: widget.controller,
            path: widget.path,
            decodeWidth: widget.decodeWidth,
          )
        : const Center(child: Icon(Icons.photo_outlined)),
  );
}

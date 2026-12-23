import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../../../core/app_controller.dart';
import '../../../../shared/widgets/protected_image.dart';

/// Loads the pictures of one page: a few at a time, in the order they came
/// into view, and none that left again before its turn.
class PictureQueue {
  PictureQueue(this._controller);
  final AppController _controller;

  static const parallel = 6;
  final _waiting = <(String, VoidCallback)>[];
  int _running = 0;

  /// Starts loading [path] and returns true, or calls [onTurn] later.
  bool request(String path, VoidCallback onTurn) {
    if (_running < parallel) {
      _start(path);
      return true;
    }
    _waiting.add((path, onTurn));
    return false;
  }

  void cancel(VoidCallback onTurn) =>
      _waiting.removeWhere((entry) => entry.$2 == onTurn);

  Future<void> _start(String path) async {
    _running++;
    try {
      // [ProtectedImage] shares this request and shows its failure.
      await _controller.mediaBytes(path);
    } catch (_) {
    } finally {
      _running--;
      if (_waiting.isNotEmpty) {
        final (next, onTurn) = _waiting.removeAt(0);
        _start(next);
        onTurn();
      }
    }
  }
}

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

/// A picture that fills its place in a scrolling page: a plain surface until
/// [queue] lets it load.
class GalleryPicture extends StatefulWidget {
  const GalleryPicture({
    super.key,
    required this.controller,
    required this.queue,
    required this.path,
    required this.decodeWidth,
  });
  final AppController controller;
  final PictureQueue queue;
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
    if (oldWidget.path == widget.path && oldWidget.queue == widget.queue) {
      return;
    }
    oldWidget.queue.cancel(_load);
    _turn++;
    _ask();
  }

  @override
  void dispose() {
    widget.queue.cancel(_load);
    super.dispose();
  }

  /// Decides for the build that follows.
  void _ask() {
    _loading = widget.controller.cachedMedia(widget.path) != null;
    if (_loading) return;
    if (_passing) {
      _askLater();
    } else {
      _loading = widget.queue.request(widget.path, _load);
    }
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
      if (widget.queue.request(widget.path, _load)) _load();
    });
  }

  void _load() => setState(() => _loading = true);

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

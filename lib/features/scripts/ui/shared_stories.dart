import 'dart:async';

import 'package:flutter/material.dart';

import '../../../app/deferred_part.dart';
import '../../../core/app_controller.dart';
import '../../../core/telemetry/perf_telemetry.dart';
import '../../../data/api_client.dart';
import '../../../shared/navigation.dart';
import '../../../shared/widgets.dart';
import '../../script_editor/ui/story/sharing/shared_story_screen.dart'
    deferred as reading;
import '../data/script_writing.dart';
import '../data/story_sharing.dart';
import 'open_editor.dart';

final _reading = DeferredPart(
  reading.loadLibrary,
  onReady: () {
    final telemetry = PerfTelemetry.instance;
    telemetry.screenNames = {
      ...telemetry.screenNames,
      reading.SharedStoryScreen: 'SharedStoryScreen',
    };
  },
);

/// Opens what somebody else shares with the member: in the editor if they
/// write along, else to be read. Completes when it is closed again.
Future<void> openSharedStory(
  BuildContext context,
  AppController controller,
  SharedStory story,
) async {
  if (story.access.writes && controller.canEditScripts) {
    return openScriptEditor(context, controller, story.productionId);
  }
  if (!_reading.ready && !await _reading.ensure(context)) return;
  if (!context.mounted) return;
  await openPage<void>(
    context,
    reading.SharedStoryScreen(controller: controller, story: story),
  );
}

/// Asks what others share with the member while the page is in front, and
/// hands it to [builder]. A failure shows nowhere: it is a small part of the
/// page. Without a connection there are those with scenes to read.
class SharedStoriesBuilder extends StatefulWidget {
  const SharedStoriesBuilder({
    super.key,
    required this.controller,
    required this.builder,
  });
  final AppController controller;
  final Widget Function(
    BuildContext context,
    List<SharedStory> stories,
    Future<void> Function() reload,
  )
  builder;

  /// The server is not asked again before that, unless the member wants it.
  static const rest = Duration(minutes: 1);

  @override
  State<SharedStoriesBuilder> createState() => _SharedStoriesBuilderState();
}

class _SharedStoriesBuilderState extends State<SharedStoriesBuilder> {
  List<SharedStory> _stories = const [];
  late final AppLifecycleListener _life;
  late String? _userId = widget.controller.user?.id;
  DateTime? _askedAt;
  bool _loaded = false, _shown = false, _looked = false;

  AppController get _controller => widget.controller;

  @override
  void initState() {
    super.initState();
    _life = AppLifecycleListener(onResume: _look);
    _controller.addListener(_changed);
  }

  @override
  void didUpdateWidget(SharedStoriesBuilder oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller == _controller) return;
    oldWidget.controller.removeListener(_changed);
    _controller.addListener(_changed);
    _changed();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _shown = TickerMode.valuesOf(context).enabled;
    _look();
  }

  @override
  void dispose() {
    _controller.removeListener(_changed);
    _life.dispose();
    super.dispose();
  }

  void _changed() {
    if (_controller.user?.id != _userId) {
      _userId = _controller.user?.id;
      _askedAt = null;
      _loaded = _looked = false;
      if (_stories.isNotEmpty) setState(() => _stories = const []);
    }
    // Only now it is known what the server can do, or it is back again.
    if (!_loaded && !_controller.isOffline) _look();
  }

  void _look() {
    final asked = _askedAt;
    if (!_shown ||
        asked != null &&
            DateTime.now().difference(asked) < SharedStoriesBuilder.rest) {
      return;
    }
    _load();
  }

  Future<void> _load() async {
    if (!_controller.sharesStories) return;
    _askedAt = DateTime.now();
    final userId = _userId;
    if (!_looked) {
      _looked = true;
      unawaited(_showKept(userId));
    }
    try {
      final stories = await _controller.sharedStories();
      if (!mounted || userId != _userId) return;
      _loaded = true;
      if (stories.isNotEmpty || _stories.isNotEmpty) {
        setState(() => _stories = stories);
      }
      // A draft the member writes along in is new to the app as well.
      if (_controller.canEditScripts &&
          stories.any(
            (s) =>
                s.access.writes &&
                _controller.productionById(s.productionId) == null,
          )) {
        await _controller.refresh(silent: true);
      }
    } catch (error) {
      if (error is ApiException && error.statusCode == 0) _askedAt = null;
    }
  }

  /// What this device has, until the server has answered.
  Future<void> _showKept(String? userId) async {
    final List<SharedStory> kept;
    try {
      kept = await _controller.keptStories();
    } catch (_) {
      return;
    }
    if (!mounted || _loaded || kept.isEmpty || userId != _userId) return;
    setState(() => _stories = kept);
  }

  @override
  Widget build(BuildContext context) =>
      widget.builder(context, _stories, _load);
}

/// A story somebody else shares with the member, as a row of a sheet.
class SharedStoryRow extends StatelessWidget {
  const SharedStoryRow({
    super.key,
    required this.story,
    required this.controller,
    required this.onClosed,
  });
  final SharedStory story;
  final AppController controller;

  /// It may be shared differently by now.
  final VoidCallback onClosed;

  @override
  Widget build(BuildContext context) => SheetRow(
    icon: Icons.auto_stories_outlined,
    title: story.title,
    subtitle: [
      if (story.by.isNotEmpty) 'Von ${story.by}',
      story.access.writes && controller.canEditScripts
          ? 'du schreibst mit'
          : sharedPartsText(scenes: story.scenes, areas: story.access.areas),
    ].join(' · '),
    onTap: () async {
      await openSharedStory(context, controller, story);
      onClosed();
    },
  );
}

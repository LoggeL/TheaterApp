import 'package:flutter/material.dart';

import '../../../../../shared/widgets.dart';
import '../../../../scripts/data/story_sharing.dart';
import '../../../domain/planning/scene_plan.dart' show sceneName;
import '../../../domain/script_source.dart';
import 'shared_scenes_view.dart' show standText;
import 'sharing_frame.dart';

/// Which of the [scenes] that were changed are to be read as they are now.
class ReleasePage extends StatefulWidget {
  const ReleasePage({
    super.key,
    required this.scenes,
    required this.shares,
    required this.send,
    required this.onRefused,
    required this.onClose,
  });
  final List<SourceScene> scenes;
  final StoryShares shares;
  final Future<void> Function(Set<String> scenes) send;
  final void Function(String message) onRefused;
  final VoidCallback onClose;

  @override
  State<ReleasePage> createState() => _ReleasePageState();
}

class _ReleasePageState extends State<ReleasePage> with SharingPage {
  /// What stays as it is.
  final _kept = <String>{};

  Set<String> get _chosen => {
    for (final scene in widget.scenes)
      if (!_kept.contains(scene.id)) scene.id,
  };

  @override
  void refused(String message) => widget.onRefused(message);

  /// Who reads it, by name.
  String _readers(SourceScene scene) => Fmt.listed([
    for (final person in widget.shares.readers)
      if (widget.shares.of(person.id).scenes.contains(scene.id)) person.name,
  ]);

  void _leave() => leave(widget.onClose, written: false);

  @override
  Widget build(BuildContext context) {
    final chosen = _chosen;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: SharingFrame(
        title: 'Neuen Stand freigeben',
        onBack: busy ? null : _leave,
        footer: BottomActionBar(
          message: busy
              ? 'Wird freigegeben …'
              : error != null
              ? 'Nicht freigegeben'
              : chosen.isEmpty
              ? 'Keine Szene gewählt'
              : Fmt.count(chosen.length, 'Szene', 'Szenen'),
          action: FilledButton(
            key: const ValueKey('share-save'),
            onPressed: busy || chosen.isEmpty
                ? null
                : () => run(() => widget.send(chosen)),
            child: const Text('Freigeben'),
          ),
        ),
        child: ListView(
          controller: scroll,
          padding: SharingFrame.inset.copyWith(bottom: StageSpace.xl),
          children: [
            ...problem(),
            if (widget.scenes.isEmpty)
              const EmptyRow('Alle lesen den Text, wie er jetzt ist.'),
            RowSheet(
              leading: false,
              children: [
                for (final (i, scene) in widget.scenes.indexed)
                  SwitchRow(
                    tileKey: ValueKey('release-${scene.id}'),
                    title: sceneName(scene),
                    subtitle: [
                      standText(widget.shares.stands[scene.id]?.at),
                      _readers(scene),
                    ].join(' · '),
                    value: chosen.contains(scene.id),
                    first: i == 0,
                    last: i == widget.scenes.length - 1,
                    onChanged: busy
                        ? null
                        : (on) => setState(
                            () => on
                                ? _kept.remove(scene.id)
                                : _kept.add(scene.id),
                          ),
                  ),
              ],
            ),
            const PageNote(
              'Danach lesen alle, denen eine Szene freigegeben ist, ihren Text '
              'von jetzt. Eine Mitteilung bekommen sie nicht.',
            ),
          ],
        ),
      ),
    );
  }
}
